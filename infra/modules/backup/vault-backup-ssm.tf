# Automated daily Bitwarden Lite (SQLite) vault archive to S3 via SSM State Manager.
# Destination bucket and KMS key ARN are baked directly into the Terraform-managed document (no user-supplied
# shell parameters) to prevent root command injection. Uses preinstalled Python 3 sqlite3 online backup API
# with PRAGMA integrity_check instead of the optional sqlite3 CLI binary, excludes live WAL/SHM files from
# raw copy, enforces umask 077, prunes stale files up front, and alerts via EventBridge on any failure.

locals {
  backup_kms_key_arn = var.kms_key_arn == null ? "" : var.kms_key_arn
}

resource "aws_ssm_document" "bitwarden_s3_backup" {
  name            = "${var.name_prefix}-bitwarden-s3-backup"
  document_type   = "Command"
  document_format = "YAML"

  content = yamlencode({
    schemaVersion = "2.2"
    description   = "Archive Bitwarden Lite SQLite database and data-protection keys, verify integrity, and upload encrypted to S3"
    mainSteps = [
      {
        action = "aws:runShellScript"
        name   = "archiveAndUploadVault"
        inputs = {
          timeoutSeconds = "600"
          runCommand = [
            "#!/bin/bash",
            "set -euo pipefail",
            "umask 077",
            "DATA_DIR='/opt/bitwarden/bwdata'",
            "BACKUP_DIR='/opt/bitwarden/backups'",
            "BUCKET='${local.backup_bucket_id}'",
            "KMS_KEY_ARN='${local.backup_kms_key_arn}'",
            "mkdir -p \"$BACKUP_DIR\"",
            "# Prune stale staging directories and archives older than 3 days before starting so repeated failures cannot fill EBS.",
            "find \"$BACKUP_DIR\" -maxdepth 1 -type d -name '.staging-*' -mmin +60 -exec rm -rf {} +",
            "find \"$BACKUP_DIR\" -maxdepth 1 -type f \\( -name 'bitwarden-vault-*.tar.gz' -o -name 'bitwarden-vault-*.tar.gz.sha256' \\) -mtime +3 -delete",
            "HAS_CONTAINER=0",
            "if command -v docker >/dev/null 2>&1 && docker ps -a --format '{{.Names}} {{.Image}}' 2>/dev/null | grep -qi 'bitwarden'; then",
            "  HAS_CONTAINER=1",
            "fi",
            "if [ ! -d \"$DATA_DIR\" ] || [ -z \"$(ls -A \"$DATA_DIR\" 2>/dev/null)\" ]; then",
            "  if [ \"$HAS_CONTAINER\" -eq 0 ]; then",
            "    echo 'No Bitwarden container deployed yet and bwdata is empty; skipping backup cleanly.'",
            "    exit 0",
            "  fi",
            "  echo 'ERROR: Bitwarden container exists but /opt/bitwarden/bwdata is empty or missing.' >&2",
            "  exit 1",
            "fi",
            "if ! command -v python3 >/dev/null 2>&1; then",
            "  echo 'ERROR: python3 is required for consistent SQLite online backup.' >&2",
            "  exit 1",
            "fi",
            "TS=$(date -u +%Y%m%dT%H%M%SZ)",
            "DATE_PREFIX=$(date -u +%Y/%m/%d)",
            "STAGING=\"$BACKUP_DIR/.staging-$TS\"",
            "ARCHIVE=\"$BACKUP_DIR/bitwarden-vault-$TS.tar.gz\"",
            "CHECKSUM=\"$ARCHIVE.sha256\"",
            "cleanup() { rm -rf \"$STAGING\"; }",
            "trap cleanup EXIT",
            "mkdir -p \"$STAGING\"",
            "# Copy non-database files (data-protection keys, attachments, config) and take consistent SQLite online backups.",
            "python3 - \"$DATA_DIR\" \"$STAGING\" <<'PYEOF'",
            "import os, shutil, sqlite3, sys",
            "src_root, dst_root = sys.argv[1], sys.argv[2]",
            "db_exts = ('.db', '.sqlite', '.sqlite3')",
            "skip_suffixes = ('-wal', '-shm', '-journal')",
            "db_count = 0",
            "for dirpath, dirnames, filenames in os.walk(src_root):",
            "    rel_dir = os.path.relpath(dirpath, src_root)",
            "    target_dir = dst_root if rel_dir == '.' else os.path.join(dst_root, rel_dir)",
            "    os.makedirs(target_dir, exist_ok=True)",
            "    for fname in filenames:",
            "        src_path = os.path.join(dirpath, fname)",
            "        dst_path = os.path.join(target_dir, fname)",
            "        lower = fname.lower()",
            "        if lower.endswith(skip_suffixes):",
            "            continue",
            "        if lower.endswith(db_exts):",
            "            src_conn = sqlite3.connect(f'file:{src_path}?mode=ro', uri=True, timeout=10.0)",
            "            dst_conn = sqlite3.connect(dst_path)",
            "            try:",
            "                src_conn.backup(dst_conn)",
            "                result = dst_conn.execute('PRAGMA integrity_check;').fetchone()",
            "                if not result or result[0] != 'ok':",
            "                    raise RuntimeError(f'SQLite integrity_check failed for {src_path}: {result}')",
            "            finally:",
            "                dst_conn.close()",
            "                src_conn.close()",
            "            db_count += 1",
            "        else:",
            "            try:",
            "                shutil.copy2(src_path, dst_path)",
            "            except FileNotFoundError:",
            "                pass",
            "if db_count == 0:",
            "    sys.stderr.write('ERROR: No SQLite database files found under /opt/bitwarden/bwdata.\\n')",
            "    sys.exit(1)",
            "print(f'Backed up and verified {db_count} SQLite database file(s).')",
            "PYEOF",
            "tar -C \"$STAGING\" -czf \"$ARCHIVE\" .",
            "chmod 0600 \"$ARCHIVE\"",
            "(cd \"$BACKUP_DIR\" && sha256sum \"$(basename \"$ARCHIVE\")\" > \"$(basename \"$CHECKSUM\")\" && sha256sum -c \"$(basename \"$CHECKSUM\")\")",
            "chmod 0600 \"$CHECKSUM\"",
            "SSE_ARGS=(--sse AES256)",
            "if [ -n \"$KMS_KEY_ARN\" ]; then",
            "  SSE_ARGS=(--sse aws:kms --sse-kms-key-id \"$KMS_KEY_ARN\")",
            "fi",
            "aws s3 cp \"$ARCHIVE\" \"s3://$BUCKET/bitwarden-vault/$DATE_PREFIX/$(basename \"$ARCHIVE\")\" \"$${SSE_ARGS[@]}\" --only-show-errors",
            "aws s3 cp \"$CHECKSUM\" \"s3://$BUCKET/bitwarden-vault/$DATE_PREFIX/$(basename \"$CHECKSUM\")\" \"$${SSE_ARGS[@]}\" --only-show-errors",
            "echo \"Uploaded s3://$BUCKET/bitwarden-vault/$DATE_PREFIX/$(basename \"$ARCHIVE\")\"",
          ]
        }
      }
    ]
  })

  tags = {
    Name = "${var.name_prefix}-bitwarden-s3-backup"
  }
}

resource "aws_ssm_association" "daily_bitwarden_backup" {
  name                = aws_ssm_document.bitwarden_s3_backup.name
  association_name    = "${var.name_prefix}-daily-bitwarden-s3-backup"
  schedule_expression = var.vault_backup_schedule_expression

  targets {
    key    = "tag:application"
    values = [var.project_name]
  }

  targets {
    key    = "tag:Role"
    values = ["bitwarden"]
  }

  depends_on = [aws_s3_bucket_policy.backups]
}

# Alert on failed daily State Manager backup association executions.
resource "aws_cloudwatch_event_rule" "ssm_backup_association_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  name        = "${var.name_prefix}-ssm-backup-association-failed"
  description = "Alert when the daily Bitwarden S3 backup State Manager association fails"

  event_pattern = jsonencode({
    source        = ["aws.ssm"]
    "detail-type" = ["EC2 State Manager Association State Change"]
    detail = {
      document-name = [aws_ssm_document.bitwarden_s3_backup.name]
      status        = ["Failed"]
    }
  })
}

resource "aws_cloudwatch_event_target" "ssm_backup_association_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  rule      = aws_cloudwatch_event_rule.ssm_backup_association_failed[0].name
  target_id = "ssm-backup-association-sns"
  arn       = var.alert_topic_arn

  input_transformer {
    input_paths = {
      association = "$.detail.association-id"
      document    = "$.detail.document-name"
      status      = "$.detail.status"
    }
    input_template = "\"[Bitwarden OPS] SSM State Manager backup association <association> (<document>) entered status <status>. Verify /opt/bitwarden/bwdata and SSM execution logs.\""
  }

  lifecycle {
    precondition {
      condition     = var.alert_topic_arn != null && var.alert_topic_arn != ""
      error_message = "alert_topic_arn must be provided when enable_failure_alerts is true."
    }
  }
}

# Alert when any on-demand or scheduled SSM Command for vault backup or OS patching fails or times out.
resource "aws_cloudwatch_event_rule" "ssm_ops_command_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  name        = "${var.name_prefix}-ssm-ops-command-failed"
  description = "Alert when a Bitwarden S3 backup or OS patching SSM command fails or times out"

  event_pattern = jsonencode({
    source        = ["aws.ssm"]
    "detail-type" = ["EC2 Command Status-change Notification"]
    detail = {
      document-name = [aws_ssm_document.bitwarden_s3_backup.name, "AWS-RunPatchBaseline"]
      status        = ["Failed", "TimedOut", "DeliveryTimedOut"]
    }
  })
}

resource "aws_cloudwatch_event_target" "ssm_ops_command_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  rule      = aws_cloudwatch_event_rule.ssm_ops_command_failed[0].name
  target_id = "ssm-ops-command-sns"
  arn       = var.alert_topic_arn

  input_transformer {
    input_paths = {
      commandId = "$.detail.command-id"
      document  = "$.detail.document-name"
      status    = "$.detail.status"
    }
    input_template = "\"[Bitwarden OPS] SSM command <commandId> (<document>) entered status <status>. Inspect output with aws ssm list-command-invocations.\""
  }

  lifecycle {
    precondition {
      condition     = var.alert_topic_arn != null && var.alert_topic_arn != ""
      error_message = "alert_topic_arn must be provided when enable_failure_alerts is true."
    }
  }
}

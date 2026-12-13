# AWS Backup vault, daily EBS snapshot plan (RPO 24h), and volume-only selection.
# Uses condition (ANDed with resources) rather than selection_tag (which AWS Backup unions with resources)
# so only EBS volumes carrying Backup = "true" are snapped, avoiding NAT root backups and duplicate EC2 jobs.
# No cold_storage_after transition is set to avoid 90-day minimum cold storage fees (lecture 2).

locals {
  effective_backup_role_arn = coalesce(
    var.backup_role_arn,
    "arn:${local.partition}:iam::${local.account_id}:role/service-role/AWSBackupDefaultServiceRole",
  )
}

resource "aws_backup_vault" "this" {
  #checkov:skip=CKV_AWS_166:Vault uses AWS-managed aws/backup encryption by default to avoid KMS Key Administrator separation-of-duties conflicts; EBS snapshots retain aws/ebs encryption.
  count = var.enable_aws_backup ? 1 : 0

  name        = "${var.name_prefix}-backup-vault"
  kms_key_arn = var.backup_vault_kms_key_arn

  # Allow clean teardown of recovery points at end of course (no Compliance Vault Lock).
  force_destroy = true

  tags = {
    Name = "${var.name_prefix}-backup-vault"
  }
}

resource "aws_backup_plan" "daily_ebs" {
  count = var.enable_aws_backup ? 1 : 0

  name = "${var.name_prefix}-daily-ebs-plan"

  rule {
    rule_name         = "daily-ebs-snapshot"
    target_vault_name = aws_backup_vault.this[0].name
    schedule          = var.ebs_backup_schedule_expression
    start_window      = 60
    completion_window = 180

    lifecycle {
      delete_after = var.ebs_snapshot_retention_days
    }

    recovery_point_tags = merge(
      data.aws_default_tags.current.tags,
      {
        BackupPlan = "${var.name_prefix}-daily-ebs-plan"
      },
    )
  }

  tags = {
    Name = "${var.name_prefix}-daily-ebs-plan"
  }
}

resource "aws_backup_selection" "ebs_volumes" {
  count = var.enable_aws_backup ? 1 : 0

  name         = "${var.name_prefix}-tagged-ebs-volumes"
  iam_role_arn = local.effective_backup_role_arn
  plan_id      = aws_backup_plan.daily_ebs[0].id

  # Condition is ANDed with resources, selecting only EBS volumes tagged Backup = "true".
  resources = [
    "arn:${local.partition}:ec2:${local.region}:${local.account_id}:volume/*",
  ]

  condition {
    string_equals {
      key   = "aws:ResourceTag/${var.backup_tag_key}"
      value = var.backup_tag_value
    }
  }
}

# Route failed, aborted, or expired AWS Backup jobs to the security alerts SNS topic via EventBridge.
# Rule name starts with "${var.name_prefix}-" to match the SNS topic policy in infra/modules/security-monitoring.
resource "aws_cloudwatch_event_rule" "backup_job_failed" {
  count = var.enable_aws_backup && var.enable_failure_alerts ? 1 : 0

  name        = "${var.name_prefix}-backup-job-failed"
  description = "Alert when an AWS Backup job fails, aborts, or expires"

  event_pattern = jsonencode({
    source        = ["aws.backup"]
    "detail-type" = ["Backup Job State Change"]
    detail = {
      state = ["FAILED", "ABORTED", "EXPIRED"]
    }
  })
}

resource "aws_cloudwatch_event_target" "backup_job_failed" {
  count = var.enable_aws_backup && var.enable_failure_alerts ? 1 : 0

  rule      = aws_cloudwatch_event_rule.backup_job_failed[0].name
  target_id = "backup-failure-sns"
  arn       = var.alert_topic_arn

  input_transformer {
    input_paths = {
      jobId    = "$.detail.backupJobId"
      resource = "$.detail.resourceArn"
      state    = "$.detail.state"
      message  = "$.detail.statusMessage"
    }
    input_template = "\"[Bitwarden OPS] AWS Backup job <jobId> entered state <state> for <resource>. Details: <message>.\""
  }

  lifecycle {
    precondition {
      condition     = var.alert_topic_arn != null && var.alert_topic_arn != ""
      error_message = "alert_topic_arn must be provided when enable_failure_alerts is true."
    }
  }
}

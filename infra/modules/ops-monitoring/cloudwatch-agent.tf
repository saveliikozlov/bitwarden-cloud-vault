# CloudWatch Log Groups (14-day retention) and CloudWatch Agent configuration stored in
# SSM Parameter Store under AmazonCloudWatch-SecurityConfig (lecture 8).
# Pre-creating log groups guarantees bounded retention and CMK encryption when enabled.

# CloudWatch Logs encrypts with the shared CMK when kms_key_arn is set; null uses AWS-managed encryption.
# trivy:ignore:AVD-AWS-0017
resource "aws_cloudwatch_log_group" "os_auth" {
  #checkov:skip=CKV_AWS_158:Encrypted with the shared CMK when enable_kms_cmk is true; AWS-managed encryption otherwise.
  #checkov:skip=CKV_AWS_338:Retention follows the 14-day project FinOps policy; CloudTrail in S3 provides 90-day audit history.
  name              = "/bitwarden/os-auth"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn

  tags = {
    Name = "${var.name_prefix}-os-auth-logs"
  }
}

# CloudWatch Logs encrypts with the shared CMK when kms_key_arn is set; null uses AWS-managed encryption.
# trivy:ignore:AVD-AWS-0017
resource "aws_cloudwatch_log_group" "bitwarden_app" {
  #checkov:skip=CKV_AWS_158:Encrypted with the shared CMK when enable_kms_cmk is true; AWS-managed encryption otherwise.
  #checkov:skip=CKV_AWS_338:Retention follows the 14-day project FinOps policy; CloudTrail in S3 provides 90-day audit history.
  name              = "/bitwarden/app"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn

  tags = {
    Name = "${var.name_prefix}-app-logs"
  }
}

# CloudWatch Agent runs as root so it can read /var/log/secure (0600 root:root), /opt/bitwarden/logs (0700 911:911),
# and EC2 IMDS (blocked for non-root local users by block-imds-nonroot.service).
# mem_used_percent naturally emits {InstanceId}; aggregation_dimensions emits (InstanceId, path) for disk
# without creating an extra InstanceId-only disk metric. Retention is enforced by Terraform on the pre-created
# log groups so the agent never needs logs:PutRetentionPolicy.
resource "aws_ssm_parameter" "cwagent_config" {
  #checkov:skip=CKV_AWS_337:Non-secret CloudWatch Agent JSON configuration; secrets live under /bitwarden/secrets/* as SecureString.
  #checkov:skip=CKV2_AWS_34:Non-secret CloudWatch Agent JSON configuration; secrets live under /bitwarden/secrets/* as SecureString.
  name        = "AmazonCloudWatch-SecurityConfig"
  description = "CloudWatch Agent config collecting memory, root disk, AL2023 /var/log/secure, and Bitwarden Lite logs"
  type        = "String"
  tier        = "Standard"

  value = jsonencode({
    agent = {
      metrics_collection_interval = 60
      run_as_user                 = "root"
    }
    metrics = {
      namespace = "CWAgent"
      append_dimensions = {
        InstanceId = "$${aws:InstanceId}"
      }
      aggregation_dimensions = [
        ["InstanceId", "path"],
      ]
      metrics_collected = {
        mem = {
          measurement                 = ["mem_used_percent"]
          metrics_collection_interval = 60
        }
        disk = {
          measurement = ["used_percent"]
          resources   = ["/"]
          ignore_file_system_types = [
            "sysfs",
            "devtmpfs",
            "tmpfs",
            "overlay",
            "squashfs",
          ]
          metrics_collection_interval = 60
        }
      }
    }
    logs = {
      logs_collected = {
        files = {
          collect_list = [
            {
              file_path       = "/var/log/secure"
              log_group_name  = aws_cloudwatch_log_group.os_auth.name
              log_stream_name = "{instance_id}/secure"
            },
            {
              file_path       = "/opt/bitwarden/logs/identity.log"
              log_group_name  = aws_cloudwatch_log_group.bitwarden_app.name
              log_stream_name = "{instance_id}/identity"
            },
            {
              file_path       = "/opt/bitwarden/logs/api.log"
              log_group_name  = aws_cloudwatch_log_group.bitwarden_app.name
              log_stream_name = "{instance_id}/api"
            },
            {
              file_path       = "/opt/bitwarden/logs/nginx/access.log"
              log_group_name  = aws_cloudwatch_log_group.bitwarden_app.name
              log_stream_name = "{instance_id}/nginx-access"
            },
            {
              file_path       = "/opt/bitwarden/logs/nginx/error.log"
              log_group_name  = aws_cloudwatch_log_group.bitwarden_app.name
              log_stream_name = "{instance_id}/nginx-error"
            },
            {
              file_path       = "/var/lib/docker/containers/*/*-json.log"
              log_group_name  = aws_cloudwatch_log_group.bitwarden_app.name
              log_stream_name = "{instance_id}/docker-json"
            },
          ]
        }
      }
    }
  })

  tags = {
    Name = "${var.name_prefix}-cwagent-config"
  }
}

# Ordered SSM Command document that waits for cloud-init bootstrap (avoiding RPM lock contention with user-data),
# installs or updates AmazonCloudWatchAgent in place, and applies the Terraform-managed SSM parameter.
resource "aws_ssm_document" "cwagent" {
  count = var.enable_cwagent_ssm_associations ? 1 : 0

  name            = "${var.name_prefix}-cwagent"
  document_type   = "Command"
  document_format = "YAML"
  target_type     = "/AWS::EC2::Instance"

  content = yamlencode({
    schemaVersion = "2.2"
    description   = "Wait for cloud-init bootstrap, install Amazon CloudWatch Agent, and apply SSM configuration"
    parameters = {
      ConfigVersion = {
        type           = "String"
        description    = "Numeric SSM Parameter Store version of AmazonCloudWatch-SecurityConfig used to trigger State Manager re-runs on config updates."
        default        = "1"
        allowedPattern = "^[0-9]+$"
      }
    }
    mainSteps = [
      {
        action = "aws:runShellScript"
        name   = "waitForBootstrap"
        inputs = {
          timeoutSeconds = "1200"
          runCommand = [
            "#!/bin/bash",
            "set -euo pipefail",
            "if command -v cloud-init >/dev/null 2>&1; then",
            "  cloud-init status --wait || true",
            "fi",
          ]
        }
      },
      {
        action = "aws:configurePackage"
        name   = "installCloudWatchAgent"
        inputs = {
          name             = "AmazonCloudWatchAgent"
          action           = "Install"
          installationType = "In-place update"
        }
      },
      {
        action = "aws:runShellScript"
        name   = "configureCloudWatchAgent"
        inputs = {
          timeoutSeconds = "300"
          runCommand = [
            "#!/bin/bash",
            "set -euo pipefail",
            "echo 'Applying ${aws_ssm_parameter.cwagent_config.name} version {{ ConfigVersion }}'",
            "/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -s -c 'ssm:${aws_ssm_parameter.cwagent_config.name}'",
          ]
        }
      },
    ]
  })

  tags = {
    Name = "${var.name_prefix}-cwagent"
  }
}

resource "aws_ssm_association" "cwagent" {
  count = var.enable_cwagent_ssm_associations ? 1 : 0

  name                = aws_ssm_document.cwagent[0].name
  association_name    = "${var.name_prefix}-cwagent"
  schedule_expression = "rate(1 day)"

  parameters = {
    ConfigVersion = tostring(aws_ssm_parameter.cwagent_config.version)
  }

  targets {
    key    = "tag:application"
    values = [var.project_name]
  }

  targets {
    key    = "tag:Role"
    values = ["bitwarden"]
  }

  depends_on = [
    aws_cloudwatch_log_group.os_auth,
    aws_cloudwatch_log_group.bitwarden_app,
  ]
}

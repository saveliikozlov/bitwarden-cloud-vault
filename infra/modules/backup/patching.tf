# Single OS patching mechanism per lecture 11: one custom Amazon Linux 2023 Patch Baseline
# registered as the regional default baseline paired with one weekly SSM Maintenance Window.
# Do NOT duplicate via AWS Systems Manager Quick Setup.
# Note on AL2023 release locking: AWS Patch Manager respects the host's pinned dnf releasever;
# see docs/runbooks/patching-runbook.md for releasever bump policy and emergency zero-day patching.

resource "aws_ssm_patch_baseline" "al2023" {
  name                              = "${var.name_prefix}-al2023-security-baseline"
  description                       = "Approve Critical and Important security updates for Amazon Linux 2023 after bake window"
  operating_system                  = "AMAZON_LINUX_2023"
  approved_patches_compliance_level = "CRITICAL"

  approval_rule {
    approve_after_days = var.patch_approve_after_days
    compliance_level   = "CRITICAL"

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["Security"]
    }

    patch_filter {
      key    = "SEVERITY"
      values = ["Critical"]
    }
  }

  approval_rule {
    approve_after_days = var.patch_approve_after_days
    compliance_level   = "HIGH"

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["Security"]
    }

    patch_filter {
      key    = "SEVERITY"
      values = ["Important"]
    }
  }

  tags = {
    Name = "${var.name_prefix}-al2023-security-baseline"
  }
}

# Register the custom baseline as the regional default for AMAZON_LINUX_2023 so the Bitwarden host
# evaluates against our Critical and Important security policy without needing an extra Patch Group tag.
resource "aws_ssm_default_patch_baseline" "al2023" {
  baseline_id      = aws_ssm_patch_baseline.al2023.id
  operating_system = "AMAZON_LINUX_2023"
}

resource "aws_ssm_maintenance_window" "patching" {
  name                       = "${var.name_prefix}-os-patching"
  description                = "Weekly Amazon Linux 2023 security patching window for the Bitwarden host"
  schedule                   = var.patch_window_schedule
  schedule_timezone          = "UTC"
  duration                   = 2
  cutoff                     = 1
  allow_unassociated_targets = false

  tags = {
    Name = "${var.name_prefix}-os-patching"
  }
}

resource "aws_ssm_maintenance_window_target" "bitwarden" {
  window_id     = aws_ssm_maintenance_window.patching.id
  name          = "${var.name_prefix}-bitwarden-host"
  description   = "Target Bitwarden EC2 host by application and Role tags"
  resource_type = "INSTANCE"

  targets {
    key    = "tag:application"
    values = [var.project_name]
  }

  targets {
    key    = "tag:Role"
    values = ["bitwarden"]
  }
}

resource "aws_ssm_maintenance_window_task" "patch_install" {
  window_id        = aws_ssm_maintenance_window.patching.id
  name             = "${var.name_prefix}-install-security-patches"
  description      = "Install approved Amazon Linux 2023 Critical and Important security updates"
  task_type        = "RUN_COMMAND"
  task_arn         = "AWS-RunPatchBaseline"
  priority         = 1
  max_concurrency  = "1"
  max_errors       = "1"
  service_role_arn = var.maintenance_window_role_arn

  targets {
    key    = "WindowTargetIds"
    values = [aws_ssm_maintenance_window_target.bitwarden.id]
  }

  task_invocation_parameters {
    run_command_parameters {
      comment         = "Install approved Amazon Linux 2023 security patches via custom Patch Baseline"
      timeout_seconds = 1800

      parameter {
        name   = "Operation"
        values = ["Install"]
      }

      parameter {
        name   = "RebootOption"
        values = ["RebootIfNeeded"]
      }
    }
  }
}

# Alert if a weekly OS patching Maintenance Window execution fails or times out.
resource "aws_cloudwatch_event_rule" "patching_window_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  name        = "${var.name_prefix}-patching-window-failed"
  description = "Alert when the weekly OS patching SSM Maintenance Window fails or times out"

  event_pattern = jsonencode({
    source        = ["aws.ssm"]
    "detail-type" = ["Maintenance Window Execution State-change Notification"]
    detail = {
      "window-id" = [aws_ssm_maintenance_window.patching.id]
      status      = ["FAILED", "TIMED_OUT"]
    }
  })
}

resource "aws_cloudwatch_event_target" "patching_window_failed" {
  count = var.enable_failure_alerts ? 1 : 0

  rule      = aws_cloudwatch_event_rule.patching_window_failed[0].name
  target_id = "patching-window-sns"
  arn       = var.alert_topic_arn

  input_transformer {
    input_paths = {
      windowId    = "$.detail.window-id"
      executionId = "$.detail.window-execution-id"
      status      = "$.detail.status"
    }
    input_template = "\"[Bitwarden OPS] SSM Maintenance Window <windowId> execution <executionId> entered status <status>. Check patch compliance and command logs.\""
  }

  lifecycle {
    precondition {
      condition     = var.alert_topic_arn != null && var.alert_topic_arn != ""
      error_message = "alert_topic_arn must be provided when enable_failure_alerts is true."
    }
  }
}

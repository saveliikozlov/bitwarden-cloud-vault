# Core GuardDuty only (CloudTrail management events, VPC Flow Logs, DNS logs).
# Paid protection plans are switched off explicitly so they do not start billing after the 30-day trial.
resource "aws_guardduty_detector" "this" {
  #checkov:skip=CKV2_AWS_3:Single-account project without AWS Organizations; delegated admin setup is described in security/enterprise-scaling-and-compliance.md.
  count = var.enable_guardduty ? 1 : 0

  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
}

resource "aws_guardduty_detector_feature" "disabled" {
  for_each = var.enable_guardduty ? toset([
    "S3_DATA_EVENTS",
    "EKS_AUDIT_LOGS",
    "EBS_MALWARE_PROTECTION",
    "RDS_LOGIN_EVENTS",
    "LAMBDA_NETWORK_LOGS",
    "RUNTIME_MONITORING",
  ]) : toset([])

  detector_id = aws_guardduty_detector.this[0].id
  name        = each.value
  status      = "DISABLED"

  # AWS adds sub-features (for example EC2_AGENT_MANAGEMENT) on its own; they are inert while the parent is disabled.
  lifecycle {
    ignore_changes = [additional_configuration]
  }
}

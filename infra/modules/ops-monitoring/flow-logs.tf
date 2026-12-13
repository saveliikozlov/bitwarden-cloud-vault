# VPC Flow Logs in REJECT mode (lecture 8) with 14-day retention to capture denied probes
# and misconfigurations while keeping CloudWatch ingestion costs minimal.

# CloudWatch Logs encrypts with the shared CMK when kms_key_arn is set; null uses AWS-managed encryption.
# trivy:ignore:AVD-AWS-0017
resource "aws_cloudwatch_log_group" "vpc_flow_logs" {
  #checkov:skip=CKV_AWS_158:Encrypted with the shared CMK when enable_kms_cmk is true; AWS-managed encryption otherwise.
  #checkov:skip=CKV_AWS_338:Retention follows the 14-day project FinOps policy; CloudTrail in S3 provides 90-day audit history.
  name              = "/bitwarden/vpc-flow-logs"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn

  tags = {
    Name = "${var.name_prefix}-vpc-flow-logs"
  }
}

data "aws_iam_policy_document" "flow_logs_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:vpc-flow-log/*"]
    }
  }
}

data "aws_iam_policy_document" "flow_logs_write" {
  statement {
    sid    = "WriteRejectedVpcFlowLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = [
      aws_cloudwatch_log_group.vpc_flow_logs.arn,
      "${aws_cloudwatch_log_group.vpc_flow_logs.arn}:*",
    ]
  }

  statement {
    sid     = "DescribeFlowLogGroups"
    effect  = "Allow"
    actions = ["logs:DescribeLogGroups"]
    resources = [
      "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:*",
    ]
  }
}

# Named Bitwarden* so BitwardenCiApplyIam in infra/modules/iam/github-oidc.tf can manage it in standard AWS accounts.
resource "aws_iam_role" "flow_logs" {
  count = var.enable_vpc_flow_logs && var.create_flow_logs_role ? 1 : 0

  name               = "BitwardenVpcFlowLogsRole"
  description        = "Least-privilege role for VPC Flow Logs delivery to /bitwarden/vpc-flow-logs"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_trust.json
}

resource "aws_iam_policy" "flow_logs" {
  count = var.enable_vpc_flow_logs && var.create_flow_logs_role ? 1 : 0

  name        = "BitwardenVpcFlowLogsPolicy"
  description = "Allow VPC Flow Logs to write rejected traffic events only to /bitwarden/vpc-flow-logs"
  policy      = data.aws_iam_policy_document.flow_logs_write.json
}

resource "aws_iam_role_policy_attachment" "flow_logs" {
  count = var.enable_vpc_flow_logs && var.create_flow_logs_role ? 1 : 0

  role       = aws_iam_role.flow_logs[0].name
  policy_arn = aws_iam_policy.flow_logs[0].arn
}

locals {
  effective_flow_logs_role_arn = var.create_flow_logs_role ? try(aws_iam_role.flow_logs[0].arn, null) : var.flow_logs_role_arn
}

resource "aws_flow_log" "vpc_reject" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  vpc_id                   = var.vpc_id
  traffic_type             = "REJECT"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.vpc_flow_logs.arn
  iam_role_arn             = local.effective_flow_logs_role_arn
  max_aggregation_interval = 60

  tags = {
    Name = "${var.name_prefix}-vpc-flow-logs-reject"
  }

  depends_on = [aws_iam_role_policy_attachment.flow_logs]

  lifecycle {
    precondition {
      condition     = local.effective_flow_logs_role_arn != null && local.effective_flow_logs_role_arn != ""
      error_message = "VPC Flow Logs require create_flow_logs_role = true (enable_iam_management = true) or a non-empty flow_logs_role_arn. Otherwise set enable_vpc_flow_logs = false."
    }
  }
}

# Customer managed Permission Boundary for developers (lecture 5).
# Allow statements only, no Condition blocks: the boundary sets the maximum, the role policy narrows it.
# Even if someone later attaches AdministratorAccess to BitwardenDevRole, the effective rights stay inside this list.
data "aws_iam_policy_document" "dev_boundary" {
  #checkov:skip=CKV_AWS_111:A permission boundary only sets the ceiling; the attached role policy scopes resources.
  #checkov:skip=CKV_AWS_356:Boundaries are kept Allow-only and condition-free by design (lecture 5); scoping lives in the role policy.
  statement {
    sid    = "ObservabilityMaximum"
    effect = "Allow"
    actions = [
      "ec2:Describe*",
      "cloudwatch:Describe*",
      "cloudwatch:Get*",
      "cloudwatch:List*",
      "logs:Describe*",
      "logs:Get*",
      "logs:FilterLogEvents",
      "logs:StartQuery",
      "logs:GetQueryResults",
      "sts:GetCallerIdentity",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "SessionManagerMaximum"
    effect = "Allow"
    actions = [
      "ssm:StartSession",
      "ssm:TerminateSession",
      "ssm:ResumeSession",
      "ssm:DescribeSessions",
      "ssm:DescribeInstanceInformation",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "dev_boundary" {
  count = local.n

  name        = "BitwardenDevBoundary"
  description = "Permission boundary: the most a developer role can ever do"
  policy      = data.aws_iam_policy_document.dev_boundary.json
}

# Boundary for BreakGlassRole: broad recovery services, but no Organizations, billing or account closure.
data "aws_iam_policy_document" "breakglass_boundary" {
  #checkov:skip=CKV_AWS_107:Emergency recovery may need to rotate credentials.
  #checkov:skip=CKV_AWS_108:Emergency recovery may need to read data; every use raises an instant alert.
  #checkov:skip=CKV_AWS_109:Emergency recovery may need to fix IAM and resource policies.
  #checkov:skip=CKV_AWS_110:Break-glass access is privileged by definition; guarded by MFA, alerting and audit-trail denies.
  #checkov:skip=CKV_AWS_111:A permission boundary only sets the ceiling for the emergency role.
  #checkov:skip=CKV_AWS_356:Service-level wildcards are intended for emergency recovery.
  #checkov:skip=CKV2_AWS_40:Break-glass needs IAM to recover from a broken access configuration.
  statement {
    sid    = "RecoveryServicesMaximum"
    effect = "Allow"
    actions = [
      "ec2:*", "elasticloadbalancing:*", "autoscaling:*", "s3:*", "kms:*", "iam:*", "sts:*",
      "ssm:*", "logs:*", "cloudwatch:*", "cloudtrail:*", "config:*", "guardduty:*", "events:*",
      "sns:*", "lambda:*", "backup:*", "acm:*", "route53:*", "secretsmanager:*",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "breakglass_boundary" {
  count = local.n

  name        = "BitwardenBreakGlassBoundary"
  description = "Permission boundary for BreakGlassRole: recovery services only"
  policy      = data.aws_iam_policy_document.breakglass_boundary.json
}

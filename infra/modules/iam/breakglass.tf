# Emergency access (lecture 10): MFA within the last 15 minutes, a permission boundary,
# explicit deny on blinding the audit trail, and an EventBridge alert on every use
# (rule breakglass-used in the security-monitoring module).
#
# IAM cannot set MaxSessionDuration below 3600 seconds. The 30-minute limit is enforced by the
# runbook (aws sts assume-role --duration-seconds 1800) and by the instant alert on AssumeRole.
data "aws_iam_policy_document" "breakglass_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = length(var.breakglass_trusted_principal_arns) > 0 ? var.breakglass_trusted_principal_arns : [local.account_root_arn]
    }

    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }

    condition {
      test     = "NumericLessThan"
      variable = "aws:MultiFactorAuthAge"
      values   = ["900"]
    }
  }
}

data "aws_iam_policy_document" "breakglass_guardrails" {
  statement {
    sid    = "NeverBlindTheAuditTrail"
    effect = "Deny"
    actions = [
      "cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "cloudtrail:UpdateTrail", "cloudtrail:PutEventSelectors",
      "guardduty:DeleteDetector", "config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder",
      "events:DisableRule", "events:DeleteRule", "events:RemoveTargets",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "breakglass_guardrails" {
  count = local.n

  name        = "BitwardenBreakGlassGuardrails"
  description = "BreakGlassRole may fix anything except the audit trail and its own alerting"
  policy      = data.aws_iam_policy_document.breakglass_guardrails.json
}

resource "aws_iam_role" "breakglass" {
  count = local.n

  name                 = "BreakGlassRole"
  description          = "Emergency access with MFA; every use triggers a security alert"
  assume_role_policy   = data.aws_iam_policy_document.breakglass_trust.json
  max_session_duration = 3600
  permissions_boundary = aws_iam_policy.breakglass_boundary[0].arn
}

resource "aws_iam_role_policy_attachment" "breakglass" {
  for_each = var.enable_iam_management ? {
    admin      = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
    guardrails = aws_iam_policy.breakglass_guardrails[0].arn
  } : {}

  role       = aws_iam_role.breakglass[0].name
  policy_arn = each.value
}

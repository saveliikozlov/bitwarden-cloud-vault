# Optional Secrets Manager demo secret with a resource policy (lecture 5).
# Terraform creates the secret container only, never a secret version, so no value reaches state or CI.
# Costs 0.40 USD per month while enabled; the primary secret store stays SSM Parameter Store SecureString.

data "aws_iam_policy_document" "demo_secret" {
  count = var.enable_secrets_manager_demo ? 1 : 0

  statement {
    sid       = "DenyReadExceptWorkload"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:PrincipalArn"
      values   = var.secret_reader_arns
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["secretsmanager:*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "DenyDeletionWithoutRecovery"
    effect    = "Deny"
    actions   = ["secretsmanager:DeleteSecret"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "secretsmanager:ForceDeleteWithoutRecovery"
      values   = ["true"]
    }
  }
}

resource "aws_secretsmanager_secret" "demo" {
  #checkov:skip=CKV2_AWS_57:Demo secret for the resource-policy control; automatic rotation needs a rotation Lambda outside the course budget.
  #checkov:skip=CKV_AWS_149:Uses the shared CMK when enable_kms_cmk is true and AWS-managed aws/secretsmanager otherwise (Learner Lab).
  count = var.enable_secrets_manager_demo ? 1 : 0

  name                    = "${var.key_alias}/demo/smtp-password"
  description             = "Demo secret: readable only by the Bitwarden workload role, TLS only, no forced deletion"
  kms_key_id              = var.enable_kms_cmk ? aws_kms_key.this[0].arn : null
  recovery_window_in_days = 7

  lifecycle {
    precondition {
      condition     = length(var.secret_reader_arns) > 0
      error_message = "secret_reader_arns must list the workload role, otherwise nobody can read the demo secret."
    }
  }
}

resource "aws_secretsmanager_secret_policy" "demo" {
  count = var.enable_secrets_manager_demo ? 1 : 0

  secret_arn          = aws_secretsmanager_secret.demo[0].arn
  policy              = data.aws_iam_policy_document.demo_secret[0].json
  block_public_policy = true
}

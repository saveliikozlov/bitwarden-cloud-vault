# GitHub Actions authenticates with short-lived OIDC tokens; no static AWS keys in GitHub secrets (lecture 10).
resource "aws_iam_openid_connect_provider" "github" {
  count = local.n

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1", "1c58a3a8518e8759bf075b76b750d4f2df264fcd"]
}

locals {
  github_oidc_arn = "arn:${local.partition}:iam::${local.account_id}:oidc-provider/token.actions.githubusercontent.com"

  # Pull requests from this repository only may plan; only the main branch may apply.
  github_subjects = {
    plan  = "repo:${var.github_repository}:pull_request"
    apply = "repo:${var.github_repository}:ref:refs/heads/main"
  }
}

data "aws_iam_policy_document" "github_trust" {
  #checkov:skip=CKV_AWS_358:Both aud and an exact (StringEquals) repo-scoped sub are enforced; Checkov cannot resolve the for_each value.
  for_each = local.github_subjects

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [each.value]
    }
  }
}

# Terraform state access shared by both CI roles (native S3 locking needs put/delete on the .tflock object).
data "aws_iam_policy_document" "terraform_state" {
  statement {
    sid       = "StateBucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]
  }

  statement {
    sid       = "StateObjects"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_bucket_arn}/*"]
  }
}

resource "aws_iam_policy" "terraform_state" {
  count = local.n

  name        = "BitwardenTerraformState"
  description = "Read and lock Terraform state in the state bucket"
  policy      = data.aws_iam_policy_document.terraform_state.json
}

# ReadOnlyAccess can read data; the plan role must still never see vault secrets or backups.
data "aws_iam_policy_document" "ci_data_guardrails" {
  # Terraform must refresh non-secret parameters (e.g. AmazonCloudWatch-SecurityConfig),
  # so direct reads are denied only under the secrets prefix.
  statement {
    sid       = "DenyVaultSecretParameters"
    effect    = "Deny"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParameterHistory"]
    resources = [local.secrets_arn]
  }

  # GetParametersByPath is authorized against the requested path only, so a recursive read of
  # /bitwarden would bypass a prefix-scoped deny. Terraform does not need it; keep it denied everywhere.
  # kms:Decrypt stays denied too, so SecureString values cannot be decrypted by any other route.
  statement {
    sid       = "DenyVaultData"
    effect    = "Deny"
    actions   = ["ssm:GetParametersByPath", "secretsmanager:GetSecretValue", "kms:Decrypt"]
    resources = ["*"]
  }

  statement {
    sid       = "DenyBackupObjects"
    effect    = "Deny"
    actions   = ["s3:GetObject"]
    resources = ["${local.backup_bucket_arn}/*"]
  }
}

resource "aws_iam_policy" "ci_data_guardrails" {
  count = local.n

  name        = "BitwardenCiDataGuardrails"
  description = "CI roles can never read secrets, decrypt data or download backups"
  policy      = data.aws_iam_policy_document.ci_data_guardrails.json
}

# The apply role builds infrastructure, but cannot blind the audit trail or touch IAM outside Bitwarden*.
data "aws_iam_policy_document" "ci_apply_iam" {
  statement {
    sid    = "ManageBitwardenIam"
    effect = "Allow"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:UpdateRole", "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy", "iam:PutRolePermissionsBoundary",
      "iam:CreatePolicy", "iam:DeletePolicy", "iam:CreatePolicyVersion", "iam:DeletePolicyVersion", "iam:TagPolicy",
      "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile",
      "iam:CreateGroup", "iam:DeleteGroup", "iam:AttachGroupPolicy", "iam:DetachGroupPolicy",
      "iam:PassRole", "iam:Get*", "iam:List*",
    ]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:role/Bitwarden*",
      "arn:${local.partition}:iam::${local.account_id}:role/BreakGlassRole",
      "arn:${local.partition}:iam::${local.account_id}:policy/Bitwarden*",
      "arn:${local.partition}:iam::${local.account_id}:instance-profile/Bitwarden*",
      "arn:${local.partition}:iam::${local.account_id}:group/Bitwarden*",
    ]
  }

  statement {
    sid    = "DenySecurityTelemetryTampering"
    effect = "Deny"
    actions = [
      "cloudtrail:StopLogging", "cloudtrail:DeleteTrail",
      "guardduty:DeleteDetector", "guardduty:DisassociateFromMasterAccount",
      "config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder", "config:DeleteDeliveryChannel",
      "organizations:LeaveOrganization",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "ci_apply_iam" {
  count = local.n

  name        = "BitwardenCiApplyIam"
  description = "Scoped IAM management for Terraform apply plus explicit deny on telemetry tampering"
  policy      = data.aws_iam_policy_document.ci_apply_iam.json
}

resource "aws_iam_role" "github" {
  for_each = var.enable_iam_management ? local.github_subjects : {}

  name                 = each.key == "plan" ? "BitwardenGitHubPlanRole" : "BitwardenGitHubApplyRole"
  description          = each.key == "plan" ? "GitHub Actions terraform plan on pull requests (read-only)" : "GitHub Actions terraform apply from main"
  assume_role_policy   = data.aws_iam_policy_document.github_trust[each.key].json
  max_session_duration = 3600

  depends_on = [aws_iam_openid_connect_provider.github]
}

locals {
  github_role_policies = var.enable_iam_management ? {
    plan-readonly    = { role = "plan", arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess" }
    plan-state       = { role = "plan", arn = aws_iam_policy.terraform_state[0].arn }
    plan-guardrails  = { role = "plan", arn = aws_iam_policy.ci_data_guardrails[0].arn }
    apply-poweruser  = { role = "apply", arn = "arn:${local.partition}:iam::aws:policy/PowerUserAccess" }
    apply-iam        = { role = "apply", arn = aws_iam_policy.ci_apply_iam[0].arn }
    apply-state      = { role = "apply", arn = aws_iam_policy.terraform_state[0].arn }
    apply-guardrails = { role = "apply", arn = aws_iam_policy.ci_data_guardrails[0].arn }
  } : {}
}

resource "aws_iam_role_policy_attachment" "github" {
  for_each = local.github_role_policies

  role       = aws_iam_role.github[each.value.role].name
  policy_arn = each.value.arn
}

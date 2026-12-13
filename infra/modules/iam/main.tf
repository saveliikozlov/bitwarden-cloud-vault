data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

locals {
  n          = var.enable_iam_management ? 1 : 0
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  account_root_arn = "arn:${local.partition}:iam::${local.account_id}:root"

  backup_bucket_arn = "arn:${local.partition}:s3:::${var.backup_bucket_name}"
  state_bucket_arn  = "arn:${local.partition}:s3:::${var.state_bucket_name}"
  secrets_arn       = "arn:${local.partition}:ssm:${local.region}:${local.account_id}:parameter${trimsuffix(var.ssm_secrets_prefix, "/")}/*"
  kms_keys_arn      = "arn:${local.partition}:kms:${local.region}:${local.account_id}:key/*"
  alerts_topic_arn  = "arn:${local.partition}:sns:${local.region}:${local.account_id}:${var.security_alerts_topic_name}"
  log_groups_arn    = "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:${trimsuffix(var.log_group_prefix, "/")}/*"

  dev_log_group_arns = [for name in var.dev_log_group_names : "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:${name}"]

  # Human roles can only be assumed with MFA used in the last hour.
  mfa_conditions = [
    { test = "Bool", variable = "aws:MultiFactorAuthPresent", values = ["true"] },
    { test = "NumericLessThan", variable = "aws:MultiFactorAuthAge", values = ["3600"] },
  ]
}

# CIS AWS Foundations 1.8-1.9: 14 characters, complexity, reuse prevention.
resource "aws_iam_account_password_policy" "cis" {
  count = local.n

  minimum_password_length        = 14
  require_uppercase_characters   = true
  require_lowercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  password_reuse_prevention      = 24
  max_password_age               = 90
}

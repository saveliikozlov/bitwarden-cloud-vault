# Security Engineer modules: IAM, KMS and security monitoring.
# Kept in a separate file so Ops and Security changes to the root module do not conflict.

variable "enable_secrets_manager_demo" {
  description = "Create one Secrets Manager demo secret with a resource policy (0.40 USD per month)."
  type        = bool
  default     = false
}

locals {
  # Principal that runs Terraform: voclabs in Learner Lab, the GitHub OIDC apply role in CI.
  # Converts arn:aws:sts::<acct>:assumed-role/<role>/<session> into arn:aws:iam::<acct>:role/<role>
  # without calling iam:GetRole (data.aws_iam_session_context), which Learner Lab denies.
  caller_arn_parts = regex("^arn:([^:]+):sts::([0-9]+):assumed-role/([^/]+)/", data.aws_caller_identity.current.arn)
  terraform_principal_arn = format(
    "arn:%s:iam::%s:role/%s",
    local.caller_arn_parts[0], local.caller_arn_parts[1], local.caller_arn_parts[2],
  )

  # Learner Lab: the pre-created LabRole plays every workload role.
  # Standard account: dedicated least-privilege roles from the IAM module.
  lab_role_arn         = var.use_learner_lab ? data.aws_iam_role.lab[0].arn : null
  workload_role_arn    = coalesce(local.lab_role_arn, module.iam.ec2_role_arn, "")
  remediation_role_arn = coalesce(local.lab_role_arn, module.iam.remediation_role_arn, "")

  kms_admin_arns = [for arn in [local.terraform_principal_arn, module.iam.security_role_arn] : arn if arn != null]
  kms_user_arns  = distinct([for arn in [local.workload_role_arn, local.remediation_role_arn] : arn if arn != ""])
}

module "iam" {
  source = "./modules/iam"

  enable_iam_management      = local.effective_features.iam_management
  name_prefix                = local.name_prefix
  state_bucket_name          = "bitwarden-cloud-vault-tfstate-${data.aws_caller_identity.current.account_id}"
  backup_bucket_name         = "${local.name_prefix}-backups-${data.aws_caller_identity.current.account_id}"
  kms_key_alias              = local.name_prefix
  security_alerts_topic_name = "${local.name_prefix}-security-alerts"
}

module "kms" {
  source = "./modules/kms"

  enable_kms_cmk = local.effective_features.kms_cmk
  key_alias      = local.name_prefix
  key_admin_arns = local.kms_admin_arns
  key_user_arns  = local.kms_user_arns

  allow_config_delivery = local.effective_features.aws_config

  enable_secrets_manager_demo = var.enable_secrets_manager_demo
  secret_reader_arns          = local.workload_role_arn != "" ? [local.workload_role_arn] : []
}

module "security_monitoring" {
  source = "./modules/security-monitoring"

  name_prefix                       = local.name_prefix
  alert_email                       = var.alert_email
  kms_key_arn                       = module.kms.key_arn
  remediation_role_arn              = local.remediation_role_arn
  create_bucket_with_cloudformation = var.use_learner_lab
  enable_guardduty                  = local.effective_features.guardduty
  enable_aws_config                 = local.effective_features.aws_config
  log_retention_days                = var.log_retention_days
}

output "security_encryption_mode" {
  description = "customer-managed-key or aws-managed-keys."
  value       = module.kms.encryption_mode
}

output "security_kms_key_arn" {
  description = "Shared CMK ARN, null in AWS-managed mode."
  value       = module.kms.key_arn
}

output "security_ssm_kms_key_id" {
  description = "Key to pass as --key-id when storing secrets in Parameter Store."
  value       = module.kms.ssm_kms_key_id
}

output "security_alerts_topic_arn" {
  description = "SNS topic for security alerts."
  value       = module.security_monitoring.security_alerts_topic_arn
}

output "security_log_bucket" {
  description = "S3 bucket for CloudTrail and Config logs."
  value       = module.security_monitoring.log_bucket_name
}

output "security_remediation_function" {
  description = "Auto-remediation Lambda function name."
  value       = module.security_monitoring.remediation_function_name
}

output "security_backup_role_arn" {
  description = "BitwardenBackupRole ARN for AWS Backup in standard accounts, null in Learner Lab (use LabRole)."
  value       = module.iam.backup_role_arn
}

output "security_demo_secret_arn" {
  description = "Secrets Manager demo secret ARN, null when the demo is disabled."
  value       = module.kms.demo_secret_arn
}

# Security Engineer modules: KMS and security monitoring.
# Kept in a separate file so Ops and Security changes to the root module do not conflict.

locals {
  # Principal that runs Terraform: voclabs in Learner Lab, the GitHub OIDC apply role in CI.
  # Converts arn:aws:sts::<acct>:assumed-role/<role>/<session> into arn:aws:iam::<acct>:role/<role>
  # without calling iam:GetRole (data.aws_iam_session_context), which Learner Lab denies.
  caller_arn_parts = regex("^arn:([^:]+):sts::([0-9]+):assumed-role/([^/]+)/", data.aws_caller_identity.current.arn)
  terraform_principal_arn = format(
    "arn:%s:iam::%s:role/%s",
    local.caller_arn_parts[0], local.caller_arn_parts[1], local.caller_arn_parts[2],
  )

  # Workload role that uses application data and runs the remediation Lambda.
  # Learner Lab: the pre-created LabRole. Standard account: roles from the IAM module.
  workload_role_arn = var.use_learner_lab ? data.aws_iam_role.lab[0].arn : ""
}

module "kms" {
  source = "./modules/kms"

  enable_kms_cmk = local.effective_features.kms_cmk
  key_alias      = local.name_prefix
  key_admin_arns = [local.terraform_principal_arn]
  key_user_arns  = compact([local.workload_role_arn])

  allow_config_delivery = local.effective_features.aws_config
}

module "security_monitoring" {
  source = "./modules/security-monitoring"

  name_prefix                       = local.name_prefix
  alert_email                       = var.alert_email
  kms_key_arn                       = module.kms.key_arn
  remediation_role_arn              = local.workload_role_arn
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

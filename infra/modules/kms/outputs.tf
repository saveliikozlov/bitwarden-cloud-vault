output "key_arn" {
  description = "ARN of the shared CMK, or null when AWS-managed keys are used."
  value       = var.enable_kms_cmk ? aws_kms_key.this[0].arn : null
}

output "key_alias_arn" {
  description = "ARN of the CMK alias, or null when AWS-managed keys are used."
  value       = var.enable_kms_cmk ? aws_kms_alias.this[0].arn : null
}

output "ssm_kms_key_id" {
  description = "Key to use for SSM SecureString parameters: the CMK alias, or the AWS-managed alias/aws/ssm."
  value       = var.enable_kms_cmk ? aws_kms_alias.this[0].name : "alias/aws/ssm"
}

output "ssm_secrets_prefix" {
  description = "Parameter Store path for application secrets."
  value       = var.ssm_secrets_prefix
}

output "encryption_mode" {
  description = "Human-readable encryption mode for documentation and outputs."
  value       = var.enable_kms_cmk ? "customer-managed-key" : "aws-managed-keys"
}

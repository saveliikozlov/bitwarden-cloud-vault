# Ops and Support backup and OS patching module wiring.
# Kept in a separate file so Ops and Security root module changes do not conflict.

variable "enable_aws_backup" {
  description = "Enable AWS Backup vault, daily EBS snapshot plan, and volume selection. Set false if Learner Lab blocks AWS Backup APIs or LabRole does not trust backup.amazonaws.com."
  type        = bool
  default     = true
}

variable "backup_role_arn" {
  description = "Optional IAM role ARN override for AWS Backup in standard AWS accounts. Null uses BitwardenBackupRole from module.iam when enable_iam_management is true. In Learner Lab mode LabRole is used automatically."
  type        = string
  default     = null
}

variable "maintenance_window_role_arn" {
  description = "Optional IAM role ARN for SSM Maintenance Window tasks. Null uses the AWS Systems Manager service-linked role."
  type        = string
  default     = null
}

module "backup" {
  source = "./modules/backup"

  name_prefix                       = local.name_prefix
  project_name                      = var.project_name
  kms_key_arn                       = module.kms.key_arn
  create_bucket_with_cloudformation = var.use_learner_lab
  enable_aws_backup                 = var.enable_aws_backup
  backup_role_arn                   = var.use_learner_lab ? data.aws_iam_role.lab[0].arn : try(coalesce(var.backup_role_arn, module.iam.backup_role_arn), null)
  maintenance_window_role_arn       = var.maintenance_window_role_arn
  enable_failure_alerts             = true
  alert_topic_arn                   = module.security_monitoring.security_alerts_topic_arn
}

output "backup_bucket_name" {
  description = "Encrypted S3 bucket storing daily Bitwarden Lite vault archives."
  value       = module.backup.backup_bucket_name
}

output "backup_vault_name" {
  description = "AWS Backup vault name, or null when enable_aws_backup is false."
  value       = module.backup.backup_vault_name
}

output "backup_ssm_document_name" {
  description = "SSM Command document for on-demand and scheduled Bitwarden vault backups."
  value       = module.backup.vault_backup_ssm_document_name
}

output "patching_baseline_id" {
  description = "Custom Amazon Linux 2023 security Patch Baseline ID."
  value       = module.backup.patch_baseline_id
}

output "patching_maintenance_window_id" {
  description = "Weekly SSM Maintenance Window ID for OS patching."
  value       = module.backup.maintenance_window_id
}

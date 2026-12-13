output "backup_bucket_name" {
  description = "S3 bucket name storing encrypted Bitwarden vault archives."
  value       = local.backup_bucket_id
}

output "backup_bucket_arn" {
  description = "ARN of the S3 backup bucket."
  value       = local.backup_bucket_arn
}

output "backup_vault_name" {
  description = "AWS Backup vault name, or null when enable_aws_backup is false."
  value       = try(aws_backup_vault.this[0].name, null)
}

output "backup_vault_arn" {
  description = "AWS Backup vault ARN, or null when enable_aws_backup is false."
  value       = try(aws_backup_vault.this[0].arn, null)
}

output "backup_plan_id" {
  description = "AWS Backup plan ID for daily EBS snapshots, or null when enable_aws_backup is false."
  value       = try(aws_backup_plan.daily_ebs[0].id, null)
}

output "vault_backup_ssm_document_name" {
  description = "SSM Command document name for on-demand or scheduled Bitwarden vault S3 backups."
  value       = aws_ssm_document.bitwarden_s3_backup.name
}

output "patch_baseline_id" {
  description = "Custom Amazon Linux 2023 security Patch Baseline ID."
  value       = aws_ssm_patch_baseline.al2023.id
}

output "maintenance_window_id" {
  description = "SSM Maintenance Window ID for weekly OS patching."
  value       = aws_ssm_maintenance_window.patching.id
}

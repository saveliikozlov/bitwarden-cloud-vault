variable "name_prefix" {
  description = "Naming prefix for backup and patching resources, for example bitwarden-prod."
  type        = string
}

variable "project_name" {
  description = "Application tag value used to target the Bitwarden EC2 host for SSM backup and patching."
  type        = string
  default     = "bitwarden"
}

variable "kms_key_arn" {
  description = "Shared KMS CMK ARN for S3 backup bucket encryption. Null falls back to AWS-managed SSE-S3 (AES256)."
  type        = string
  default     = null
}

variable "create_bucket_with_cloudformation" {
  description = "Create the bare S3 backup bucket via CloudFormation. Required in Learner Lab where an SCP denies s3:GetBucketObjectLockConfiguration."
  type        = bool
  default     = false
}

variable "backup_retention_days" {
  description = "Days before current Bitwarden vault archives expire from S3 (total object lifetime including noncurrent versions is up to current + noncurrent days). No cold storage transition is configured to avoid 90-day minimum fees."
  type        = number
  default     = 30

  validation {
    condition     = var.backup_retention_days >= 7 && var.backup_retention_days <= 90
    error_message = "backup_retention_days must stay between 7 and 90 days."
  }
}

variable "backup_noncurrent_retention_days" {
  description = "Days before noncurrent S3 object versions expire from the backup bucket."
  type        = number
  default     = 30

  validation {
    condition     = var.backup_noncurrent_retention_days >= 7 && var.backup_noncurrent_retention_days <= 90
    error_message = "backup_noncurrent_retention_days must stay between 7 and 90 days."
  }
}

variable "enable_aws_backup" {
  description = "Create the AWS Backup vault, daily EBS snapshot plan, and volume selection. Set false if Learner Lab blocks AWS Backup APIs or LabRole cannot be assumed by backup.amazonaws.com."
  type        = bool
  default     = true
}

variable "backup_role_arn" {
  description = "IAM role ARN assumed by AWS Backup for EBS snapshots. Null defaults to AWSBackupDefaultServiceRole."
  type        = string
  default     = null
}

variable "backup_vault_kms_key_arn" {
  description = "Optional dedicated KMS key ARN for the AWS Backup vault. Null uses the AWS-managed aws/backup key to avoid KMS Key Administrator separation-of-duties conflicts."
  type        = string
  default     = null
}

variable "ebs_snapshot_retention_days" {
  description = "Retention period in days for daily AWS Backup EBS recovery points."
  type        = number
  default     = 14

  validation {
    condition     = var.ebs_snapshot_retention_days >= 7 && var.ebs_snapshot_retention_days <= 30
    error_message = "ebs_snapshot_retention_days must stay between 7 and 30 days for FinOps control."
  }
}

variable "backup_tag_key" {
  description = "Tag key used by AWS Backup to select stateful EBS volumes."
  type        = string
  default     = "Backup"
}

variable "backup_tag_value" {
  description = "Tag value used by AWS Backup to select stateful EBS volumes."
  type        = string
  default     = "true"
}

variable "enable_failure_alerts" {
  description = "Create EventBridge rules forwarding AWS Backup, SSM vault backup, and OS patching failures to alert_topic_arn. Kept as a separate bool so count never depends on an unknown SNS ARN at plan time."
  type        = bool
  default     = false
}

variable "alert_topic_arn" {
  description = "SNS topic ARN notified by EventBridge when AWS Backup, SSM vault backup, or OS patching fails. Required when enable_failure_alerts is true."
  type        = string
  default     = null
}

variable "vault_backup_schedule_expression" {
  description = "Cron schedule for daily SSM Bitwarden Lite archive uploads to S3 (default 02:00 UTC, 1 hour before EBS snapshot)."
  type        = string
  default     = "cron(0 2 * * ? *)"
}

variable "ebs_backup_schedule_expression" {
  description = "Cron schedule for daily AWS Backup EBS snapshots (default 03:00 UTC for 24-hour RPO)."
  type        = string
  default     = "cron(0 3 * * ? *)"
}

variable "patch_window_schedule" {
  description = "Cron schedule for the weekly SSM Maintenance Window OS patching run (default Sundays 04:00 UTC, after daily backups)."
  type        = string
  default     = "cron(0 4 ? * SUN *)"
}

variable "patch_approve_after_days" {
  description = "Days to wait before Critical and Important Amazon Linux 2023 security patches are auto-approved."
  type        = number
  default     = 3

  validation {
    condition     = var.patch_approve_after_days >= 0 && var.patch_approve_after_days <= 14
    error_message = "patch_approve_after_days must be between 0 and 14 days."
  }
}

variable "maintenance_window_role_arn" {
  description = "Optional IAM role ARN for SSM Maintenance Window task execution. Null lets AWS Systems Manager use its service-linked role."
  type        = string
  default     = null
}

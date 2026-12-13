variable "enable_iam_management" {
  description = "Create IAM roles, groups, boundaries and the GitHub OIDC provider. False in Learner Lab, where iam:CreateRole is denied."
  type        = bool
  default     = false
}

variable "name_prefix" {
  description = "Naming prefix used to build resource names, for example bitwarden-prod."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository (owner/name) allowed to assume the CI roles through OIDC."
  type        = string
  default     = "saveliikozlov/bitwarden-cloud-vault"
}

variable "state_bucket_name" {
  description = "S3 bucket holding Terraform state, used by the CI roles."
  type        = string
}

variable "backup_bucket_name" {
  description = "S3 bucket for Bitwarden backups (write-only for the EC2 role)."
  type        = string
}

variable "kms_key_alias" {
  description = "Alias of the shared CMK, without the alias/ prefix. Policies reference the key by alias to avoid a dependency cycle with the kms module."
  type        = string
}

variable "security_alerts_topic_name" {
  description = "Name of the security alerts SNS topic the remediation role publishes to."
  type        = string
}

variable "ssm_secrets_prefix" {
  description = "Parameter Store path of application secrets."
  type        = string
  default     = "/bitwarden/secrets/"
}

variable "log_group_prefix" {
  description = "CloudWatch Logs group prefix the Bitwarden host may write to."
  type        = string
  default     = "/bitwarden/"
}

variable "dev_log_group_names" {
  description = "CloudWatch Logs groups the App Developer role may read. Host auth logs, VPC Flow Logs and Session Manager transcripts are excluded on purpose."
  type        = list(string)
  default     = ["/bitwarden/app"]
}

variable "breakglass_trusted_principal_arns" {
  description = "Principals allowed to assume BreakGlassRole (with MFA). Empty means any IAM user in this account with MFA."
  type        = list(string)
  default     = []
}

variable "role_max_session_seconds" {
  description = "Maximum session length for the team roles."
  type        = number
  default     = 3600
}

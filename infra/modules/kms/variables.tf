variable "enable_kms_cmk" {
  description = "Create the shared Customer Managed Key. When false, AWS-managed keys (aws/s3, aws/ssm, aws/ebs) are used instead."
  type        = bool
  default     = false
}

variable "key_alias" {
  description = "Alias name for the shared key, without the alias/ prefix."
  type        = string
  default     = "bitwarden-prod"
}

variable "key_admin_arns" {
  description = "IAM role ARNs that manage the key lifecycle and policy (Key Administrators). They get no Decrypt on application data."
  type        = list(string)

  validation {
    condition     = length(var.key_admin_arns) > 0
    error_message = "At least one key administrator is required, otherwise the key policy would lock everyone out."
  }
}

variable "key_user_arns" {
  description = "IAM role ARNs of workloads that encrypt and decrypt application data through AWS services (Key Users)."
  type        = list(string)
  default     = []
}

variable "deletion_window_in_days" {
  description = "Waiting period before the key is destroyed after scheduling deletion."
  type        = number
  default     = 7

  validation {
    condition     = var.deletion_window_in_days >= 7 && var.deletion_window_in_days <= 30
    error_message = "deletion_window_in_days must be between 7 and 30."
  }
}

variable "enable_ebs_default_encryption" {
  description = "Turn on account-level EBS encryption by default in the current region."
  type        = bool
  default     = true
}

variable "ssm_secrets_prefix" {
  description = "SSM Parameter Store path that holds application secrets as SecureString."
  type        = string
  default     = "/bitwarden/secrets/"
}

variable "allow_config_delivery" {
  description = "Let the AWS Config service-linked role encrypt deliveries to the log bucket with this key."
  type        = bool
  default     = false
}

variable "enable_secrets_manager_demo" {
  description = "Create one Secrets Manager demo secret with a resource policy (0.40 USD per month). The value is set outside Terraform."
  type        = bool
  default     = false
}

variable "secret_reader_arns" {
  description = "IAM role ARNs allowed to read the demo secret (the Bitwarden workload role)."
  type        = list(string)
  default     = []
}

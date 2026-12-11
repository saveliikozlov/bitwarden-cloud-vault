variable "name_prefix" {
  description = "Naming prefix for all resources, for example bitwarden-prod."
  type        = string
}

variable "alert_email" {
  description = "Email address subscribed to the security alerts SNS topic. Empty string skips the subscription."
  type        = string
  default     = ""
}

variable "kms_key_arn" {
  description = "Shared CMK ARN for the log bucket, CloudTrail, SNS and CloudWatch Logs. Null falls back to AWS-managed encryption."
  type        = string
  default     = null
}

variable "remediation_role_arn" {
  description = "Execution role for the remediation Lambda: LabRole in Learner Lab, a dedicated role from the IAM module otherwise."
  type        = string
}

variable "config_role_arn" {
  description = "IAM role used by the AWS Config recorder. Null uses the AWSServiceRoleForConfig service-linked role."
  type        = string
  default     = null
}

variable "create_bucket_with_cloudformation" {
  description = "Create the bare log bucket through CloudFormation. Needed in Learner Lab, where an SCP blocks the object lock read done by aws_s3_bucket."
  type        = bool
  default     = false
}

variable "enable_guardduty" {
  description = "Enable the GuardDuty detector (core data sources only, no paid protection plans)."
  type        = bool
  default     = false
}

variable "enable_aws_config" {
  description = "Enable the scoped AWS Config recorder and six managed rules."
  type        = bool
  default     = false
}

variable "admin_ports" {
  description = "TCP ports that must never be open to 0.0.0.0/0 or ::/0. Rules opening them are revoked automatically."
  type        = list(number)
  default     = [22, 3389]
}

variable "breakglass_role_name" {
  description = "Name of the emergency role whose every use raises an alert."
  type        = string
  default     = "BreakGlassRole"
}

variable "log_retention_days" {
  description = "Retention for the remediation Lambda log group."
  type        = number
  default     = 14
}

variable "log_expiration_days" {
  description = "Days after which CloudTrail and Config objects expire from the log bucket."
  type        = number
  default     = 90
}

variable "required_tag_keys" {
  description = "Tag keys checked by the AWS Config required-tags rule (maximum 6)."
  type        = list(string)
  default     = ["application", "owner", "environment", "costcenter"]

  validation {
    condition     = length(var.required_tag_keys) > 0 && length(var.required_tag_keys) <= 6
    error_message = "required_tag_keys must contain between 1 and 6 keys."
  }
}

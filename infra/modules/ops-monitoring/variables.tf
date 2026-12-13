variable "name_prefix" {
  description = "Naming prefix for operational monitoring resources, for example bitwarden-prod."
  type        = string
}

variable "project_name" {
  description = "Application tag value used to target the Bitwarden EC2 host for CloudWatch Agent SSM associations."
  type        = string
  default     = "bitwarden"
}

variable "vpc_id" {
  description = "Custom VPC ID monitored by REJECT-mode VPC Flow Logs."
  type        = string
}

variable "bitwarden_instance_id" {
  description = "EC2 instance ID of the Bitwarden Lite host."
  type        = string
}

variable "nat_instance_id" {
  description = "EC2 instance ID of the budget fck-nat NAT instance."
  type        = string
}

variable "enable_alb_monitoring" {
  description = "Include ALB 5xx alarm and ALB dashboard widgets. Kept as a separate bool matching enable_alb so count never depends on unknown attributes."
  type        = bool
  default     = true
}

variable "enable_healthy_host_alarm" {
  description = "Create the ALB HealthyHostCount alarm when enable_alb_monitoring is true. Keep false until the HTTPS listener is attached and Bitwarden Lite is deployed."
  type        = bool
  default     = true
}

variable "alb_arn_suffix" {
  description = "ALB ARN suffix for CloudWatch metrics and alarms when enable_alb_monitoring is true."
  type        = string
  default     = null
}

variable "target_group_arn_suffix" {
  description = "ALB target group ARN suffix for HealthyHostCount metrics and alarms when enable_alb_monitoring is true."
  type        = string
  default     = null
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days for VPC Flow Logs, OS auth logs, and Bitwarden application logs."
  type        = number
  default     = 14

  validation {
    condition     = contains([7, 14, 30], var.log_retention_days)
    error_message = "log_retention_days must be 7, 14, or 30."
  }
}

variable "kms_key_arn" {
  description = "Shared KMS CMK ARN for CloudWatch Log Group encryption. Null falls back to AWS-managed CloudWatch Logs encryption."
  type        = string
  default     = null
}

variable "enable_vpc_flow_logs" {
  description = "Enable REJECT-only VPC Flow Logs to CloudWatch Logs. Set false if Learner Lab LabRole cannot be assumed by vpc-flow-logs.amazonaws.com."
  type        = bool
  default     = true
}

variable "create_flow_logs_role" {
  description = "Create a least-privilege BitwardenVpcFlowLogsRole IAM role for VPC Flow Logs. False in Learner Lab where iam:CreateRole is denied."
  type        = bool
  default     = false
}

variable "flow_logs_role_arn" {
  description = "Existing IAM role ARN used by VPC Flow Logs when create_flow_logs_role is false (LabRole in Learner Lab)."
  type        = string
  default     = null
}

variable "enable_cwagent_ssm_associations" {
  description = "Install and configure Amazon CloudWatch Agent automatically via an ordered SSM Command document and daily State Manager association."
  type        = bool
  default     = true
}

variable "enable_nat_recovery_action" {
  description = "Attach the EC2 automatic recovery action to the fck-nat system status alarm. Set false if AWS Academy Learner Lab denies service-linked role creation for EC2 alarm actions."
  type        = bool
  default     = true
}

variable "enable_alarm_notifications" {
  description = "Attach alert_topic_arn as the SNS action on operational CloudWatch alarms."
  type        = bool
  default     = false
}

variable "alert_topic_arn" {
  description = "SNS topic ARN for operational CloudWatch alarms when enable_alarm_notifications is true."
  type        = string
  default     = null
}

variable "enable_budgets" {
  description = "Create the AWS Budgets monthly cost alert threshold with 50% actual, 90% actual, and 90% forecasted gross-spend email alerts."
  type        = bool
  default     = false
}

variable "monthly_budget_limit_usd" {
  description = "Monthly AWS Budgets cost alert threshold in USD (excludes credits and refunds)."
  type        = number
  default     = 50

  validation {
    condition     = var.monthly_budget_limit_usd > 0 && var.monthly_budget_limit_usd <= 50
    error_message = "monthly_budget_limit_usd must stay between 1 and 50 USD."
  }
}

variable "alert_email" {
  description = "Email address notified by AWS Budgets thresholds when enable_budgets is true."
  type        = string
  default     = ""
}

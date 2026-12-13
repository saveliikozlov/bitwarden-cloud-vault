# Ops and Support operational monitoring and FinOps budgets module wiring.
# Kept in a separate file so Ops and Security root module changes do not conflict.

variable "enable_vpc_flow_logs" {
  description = "Enable REJECT-mode VPC Flow Logs to CloudWatch Logs. Automatically skipped in Learner Lab if LabRole does not trust vpc-flow-logs.amazonaws.com."
  type        = bool
  default     = true
}

variable "flow_logs_role_arn" {
  description = "Optional existing IAM role ARN for VPC Flow Logs (overrides LabRole in Learner Lab or BitwardenVpcFlowLogsRole in standard accounts)."
  type        = string
  default     = null
}

variable "bitwarden_deployed" {
  description = "Set true after Bitwarden Lite is running on the EC2 host to enable the ALB HealthyHostCount alarm."
  type        = bool
  default     = false
}

variable "enable_nat_recovery_action" {
  description = "Attach the EC2 automatic recovery action to the fck-nat system status alarm. Set false if Learner Lab denies service-linked role creation for EC2 alarm actions."
  type        = bool
  default     = true
}

locals {
  lab_role_allows_flow_logs = var.use_learner_lab ? strcontains(
    try(data.aws_iam_role.lab[0].assume_role_policy, ""),
    "vpc-flow-logs.amazonaws.com",
  ) : false

  ops_flow_logs_role_arn = var.flow_logs_role_arn != null ? var.flow_logs_role_arn : (
    var.use_learner_lab ? data.aws_iam_role.lab[0].arn : null
  )

  ops_create_flow_logs_role = local.effective_features.iam_management && var.flow_logs_role_arn == null

  ops_enable_vpc_flow_logs = var.enable_vpc_flow_logs && (
    !var.use_learner_lab || var.flow_logs_role_arn != null || local.lab_role_allows_flow_logs
  )
}

module "ops_monitoring" {
  source = "./modules/ops-monitoring"

  name_prefix                = local.name_prefix
  project_name               = var.project_name
  vpc_id                     = module.vpc.vpc_id
  bitwarden_instance_id      = module.compute.instance_id
  nat_instance_id            = module.vpc.nat_instance_id
  enable_alb_monitoring      = var.enable_alb
  enable_healthy_host_alarm  = var.enable_alb && var.enable_https_listener && var.bitwarden_deployed
  alb_arn_suffix             = module.compute.alb_arn_suffix
  target_group_arn_suffix    = module.compute.target_group_arn_suffix
  log_retention_days         = var.log_retention_days
  kms_key_arn                = module.kms.key_arn
  enable_vpc_flow_logs       = local.ops_enable_vpc_flow_logs
  create_flow_logs_role      = local.ops_create_flow_logs_role
  flow_logs_role_arn         = local.ops_flow_logs_role_arn
  enable_nat_recovery_action = var.enable_nat_recovery_action
  enable_alarm_notifications = true
  alert_topic_arn            = module.security_monitoring.security_alerts_topic_arn
  enable_budgets             = local.effective_features.budgets
  monthly_budget_limit_usd   = var.monthly_budget_limit_usd
  alert_email                = var.alert_email
}

check "learner_lab_flow_logs_trust" {
  assert {
    condition     = !var.enable_vpc_flow_logs || local.ops_enable_vpc_flow_logs
    error_message = "VPC Flow Logs were skipped because Learner Lab role ${var.lab_role_name} does not trust vpc-flow-logs.amazonaws.com. Provide flow_logs_role_arn or set enable_vpc_flow_logs = false."
  }
}

check "ops_alert_email_configured" {
  assert {
    condition     = var.alert_email != ""
    error_message = "alert_email is empty; CloudWatch operational alarms publish to SNS without an email subscriber until alert_email is configured."
  }
}

output "ops_dashboard_name" {
  description = "CloudWatch Dashboard name for Bitwarden operational telemetry."
  value       = module.ops_monitoring.dashboard_name
}

output "ops_cwagent_config_parameter" {
  description = "SSM Parameter Store name for CloudWatch Agent configuration."
  value       = module.ops_monitoring.cwagent_config_parameter_name
}

output "ops_vpc_flow_logs_enabled" {
  description = "Whether REJECT-mode VPC Flow Logs are active."
  value       = module.ops_monitoring.vpc_flow_logs_enabled
}

output "ops_vpc_flow_logs_group" {
  description = "CloudWatch Log Group storing REJECT-mode VPC Flow Logs."
  value       = module.ops_monitoring.vpc_flow_logs_log_group_name
}

output "ops_budget_name" {
  description = "AWS Budgets monthly cost alert threshold name, or null when enable_budgets is false."
  value       = module.ops_monitoring.budget_name
}

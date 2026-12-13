output "vpc_flow_logs_enabled" {
  description = "Whether the REJECT-mode VPC Flow Log resource is enabled."
  value       = length(aws_flow_log.vpc_reject) > 0
}

output "vpc_flow_logs_log_group_name" {
  description = "CloudWatch Log Group storing REJECT-mode VPC Flow Logs."
  value       = aws_cloudwatch_log_group.vpc_flow_logs.name
}

output "os_auth_log_group_name" {
  description = "CloudWatch Log Group storing Amazon Linux 2023 /var/log/secure logs."
  value       = aws_cloudwatch_log_group.os_auth.name
}

output "bitwarden_app_log_group_name" {
  description = "CloudWatch Log Group storing Bitwarden Lite application and Docker JSON logs."
  value       = aws_cloudwatch_log_group.bitwarden_app.name
}

output "cwagent_config_parameter_name" {
  description = "SSM Parameter Store name holding the CloudWatch Agent JSON configuration."
  value       = aws_ssm_parameter.cwagent_config.name
}

output "dashboard_name" {
  description = "CloudWatch Dashboard name for operational monitoring."
  value       = aws_cloudwatch_dashboard.ops.dashboard_name
}

output "budget_name" {
  description = "AWS Budgets monthly cost alert threshold name, or null when enable_budgets is false."
  value       = try(aws_budgets_budget.monthly_ceiling[0].name, null)
}

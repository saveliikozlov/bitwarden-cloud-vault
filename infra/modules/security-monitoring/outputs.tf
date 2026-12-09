output "security_alerts_topic_arn" {
  description = "SNS topic that receives all security alerts."
  value       = aws_sns_topic.security_alerts.arn
}

output "log_bucket_name" {
  description = "S3 bucket holding CloudTrail and AWS Config logs."
  value       = aws_s3_bucket.logs.id
}

output "cloudtrail_arn" {
  description = "ARN of the multi-region management events trail."
  value       = aws_cloudtrail.this.arn
}

output "remediation_function_name" {
  description = "Name of the auto-remediation Lambda function."
  value       = aws_lambda_function.remediation.function_name
}

output "guardduty_detector_id" {
  description = "GuardDuty detector ID, or null when GuardDuty is disabled."
  value       = var.enable_guardduty ? aws_guardduty_detector.this[0].id : null
}

output "config_rule_names" {
  description = "Names of the AWS Config managed rules, empty when Config is disabled."
  value       = [for rule in aws_config_config_rule.this : rule.name]
}

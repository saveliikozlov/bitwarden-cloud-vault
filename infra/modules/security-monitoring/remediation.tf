data "archive_file" "remediation" {
  type        = "zip"
  source_file = "${path.module}/lambda/remediate.py"
  output_path = "${path.module}/.build/remediate.zip"
}

resource "aws_cloudwatch_log_group" "remediation" {
  #checkov:skip=CKV_AWS_338:Retention follows the project-wide log_retention_days (14 days) for the 50 USD budget; the audit trail is CloudTrail in S3.
  name              = "/aws/lambda/${var.name_prefix}-security-autoremediation"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

resource "aws_lambda_function" "remediation" {
  #checkov:skip=CKV_AWS_50:X-Ray tracing adds cost and needs extra permissions on LabRole; CloudWatch Logs cover debugging.
  #checkov:skip=CKV_AWS_115:Reserved concurrency can fail in Learner Lab accounts with the minimum concurrency quota.
  #checkov:skip=CKV_AWS_116:Failures are reported to SNS by the function and by the Errors alarm instead of a DLQ.
  #checkov:skip=CKV_AWS_117:The function only calls AWS APIs; a VPC would require NAT or several interface endpoints.
  #checkov:skip=CKV_AWS_173:Environment variables hold only a topic ARN and port list, no secrets.
  #checkov:skip=CKV_AWS_272:Code signing needs AWS Signer, out of scope for the course budget.
  function_name    = "${var.name_prefix}-security-autoremediation"
  description      = "Revokes world-open admin ports and restores S3 Block Public Access"
  role             = var.remediation_role_arn
  runtime          = "python3.12"
  handler          = "remediate.handler"
  filename         = data.archive_file.remediation.output_path
  source_code_hash = data.archive_file.remediation.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      SNS_TOPIC_ARN = aws_sns_topic.security_alerts.arn
      ADMIN_PORTS   = join(",", [for port in var.admin_ports : tostring(port)])
    }
  }

  depends_on = [aws_cloudwatch_log_group.remediation]

  lifecycle {
    precondition {
      condition     = var.remediation_role_arn != ""
      error_message = "remediation_role_arn is empty: use Learner Lab mode (LabRole) or pass the role from the IAM module."
    }
  }
}

resource "aws_cloudwatch_event_rule" "remediation" {
  name        = "${var.name_prefix}-auto-remediation"
  description = "Open admin port in a Security Group or change to S3 public access"

  event_pattern = jsonencode({
    "detail-type" = ["AWS API Call via CloudTrail"]
    source        = ["aws.ec2", "aws.s3"]
    detail = {
      eventSource = ["ec2.amazonaws.com", "s3.amazonaws.com"]
      eventName = [
        "AuthorizeSecurityGroupIngress",
        "PutBucketPolicy",
        "PutBucketAcl",
        "PutBucketPublicAccessBlock",
        "DeleteBucketPublicAccessBlock",
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "remediation" {
  rule      = aws_cloudwatch_event_rule.remediation.name
  target_id = "security-autoremediation-lambda"
  arn       = aws_lambda_function.remediation.arn
}

resource "aws_lambda_permission" "remediation" {
  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.remediation.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.remediation.arn
}

# If the function itself breaks, somebody must still hear about it.
resource "aws_cloudwatch_metric_alarm" "remediation_errors" {
  alarm_name          = "${var.name_prefix}-security-autoremediation-errors"
  alarm_description   = "The security auto-remediation Lambda failed. A risky change may not have been rolled back."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security_alerts.arn]

  dimensions = {
    FunctionName = aws_lambda_function.remediation.function_name
  }
}

resource "aws_sns_topic" "security_alerts" {
  #checkov:skip=CKV_AWS_26:Encrypted with the shared CMK when enable_kms_cmk is true. The AWS-managed aws/sns key cannot be used because EventBridge is not allowed to use it.
  name              = "${var.name_prefix}-security-alerts"
  kms_master_key_id = var.kms_key_arn
}

data "aws_iam_policy_document" "security_alerts" {
  statement {
    sid       = "AllowEventBridgeRulesFromThisModule"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.security_alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:events:${local.region}:${local.account_id}:rule/${var.name_prefix}-*"]
    }
  }

  statement {
    sid       = "AllowCloudWatchAlarms"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.security_alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "AllowAccountPrincipalsManageAndPublish"
    effect    = "Allow"
    resources = [aws_sns_topic.security_alerts.arn]
    actions = [
      "sns:Publish",
      "sns:Subscribe",
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:ListSubscriptionsByTopic",
    ]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }
}

resource "aws_sns_topic_policy" "security_alerts" {
  arn    = aws_sns_topic.security_alerts.arn
  policy = data.aws_iam_policy_document.security_alerts.json
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.security_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Rules that only alert. Rules that also remediate live in remediation.tf.
locals {
  alert_rules = {
    root-activity = {
      description = "Root user console sign-in or API call"
      pattern = {
        "detail-type" = ["AWS Console Sign In via CloudTrail", "AWS API Call via CloudTrail"]
        detail = {
          userIdentity = { type = ["Root"] }
        }
      }
      input_paths = {
        event  = "$.detail.eventName"
        ip     = "$.detail.sourceIPAddress"
        time   = "$.detail.eventTime"
        region = "$.detail.awsRegion"
      }
      template = "CRITICAL: the root user was used. Event <event> from IP <ip> at <time> in <region>. Root must never be used day to day. Follow the incident response runbook."
    }

    breakglass-used = {
      description = "Emergency BreakGlassRole was assumed"
      pattern = {
        source        = ["aws.sts"]
        "detail-type" = ["AWS API Call via CloudTrail"]
        detail = {
          eventName         = ["AssumeRole"]
          requestParameters = { roleArn = [{ suffix = ":role/${var.breakglass_role_name}" }] }
        }
      }
      input_paths = {
        actor = "$.detail.userIdentity.arn"
        ip    = "$.detail.sourceIPAddress"
        time  = "$.detail.eventTime"
      }
      template = "HIGH: ${var.breakglass_role_name} was assumed by <actor> from IP <ip> at <time>. Confirm this was an approved emergency, otherwise treat it as an incident."
    }

    guardduty-high = {
      description = "GuardDuty finding with severity 7 or higher"
      pattern = {
        source        = ["aws.guardduty"]
        "detail-type" = ["GuardDuty Finding"]
        detail = {
          severity = [{ numeric = [">=", 7] }]
        }
      }
      input_paths = {
        severity = "$.detail.severity"
        type     = "$.detail.type"
        title    = "$.detail.title"
        resource = "$.detail.resource.resourceType"
        id       = "$.detail.id"
      }
      template = "HIGH GuardDuty finding (severity <severity>): <title>. Type: <type>. Resource: <resource>. Finding ID: <id>."
    }

    security-telemetry-tampering = {
      description = "Attempt to stop or change CloudTrail, GuardDuty, Config or Flow Logs"
      pattern = {
        "detail-type" = ["AWS API Call via CloudTrail"]
        detail = {
          eventName = [
            "StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors",
            "DeleteDetector", "UpdateDetector", "DisassociateFromMasterAccount",
            "StopConfigurationRecorder", "DeleteConfigurationRecorder", "DeleteDeliveryChannel",
            "DeleteFlowLogs",
          ]
        }
      }
      input_paths = {
        event = "$.detail.eventName"
        actor = "$.detail.userIdentity.arn"
        ip    = "$.detail.sourceIPAddress"
        time  = "$.detail.eventTime"
      }
      template = "HIGH: security telemetry was changed. <event> by <actor> from IP <ip> at <time>. Verify this was a planned Terraform change."
    }
  }
}

resource "aws_cloudwatch_event_rule" "alert" {
  for_each = local.alert_rules

  name          = "${var.name_prefix}-${each.key}"
  description   = each.value.description
  event_pattern = jsonencode(each.value.pattern)
}

resource "aws_cloudwatch_event_target" "alert" {
  for_each = local.alert_rules

  rule      = aws_cloudwatch_event_rule.alert[each.key].name
  target_id = "security-alerts-sns"
  arn       = aws_sns_topic.security_alerts.arn

  input_transformer {
    input_paths    = each.value.input_paths
    input_template = "\"[Bitwarden SECURITY] ${each.value.template}\""
  }
}

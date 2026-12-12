# Operational CloudWatch Alarms sized to stay within the 10-alarm-metric AWS Free Tier
# alongside the 1 remediation_errors alarm in infra/modules/security-monitoring (9 + 1 = 10 metrics):
# - Bitwarden CPU > 80% (1 metric)
# - Bitwarden root disk > 80% (1 metric)
# - ALB ELB + Target 5xx >= 5 (2 metrics via FILL metric math)
# - ALB HealthyHostCount < 1 (1 metric)
# - Bitwarden NetworkIn Anomaly Detection (3 metrics: base + upper/lower band)
# - NAT Instance StatusCheckFailed_System with EC2 auto-recovery (1 metric)

resource "aws_cloudwatch_metric_alarm" "bitwarden_cpu_high" {
  alarm_name          = "${var.name_prefix}-bitwarden-cpu-high"
  alarm_description   = "Bitwarden EC2 CPU utilization exceeded 80% for 10 minutes."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "missing"
  alarm_actions       = local.alarm_sns_actions
  ok_actions          = local.alarm_sns_actions

  dimensions = {
    InstanceId = var.bitwarden_instance_id
  }

  lifecycle {
    precondition {
      condition     = !var.enable_alarm_notifications || (var.alert_topic_arn != null && var.alert_topic_arn != "")
      error_message = "alert_topic_arn must be provided when enable_alarm_notifications is true."
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "bitwarden_disk_high" {
  alarm_name          = "${var.name_prefix}-bitwarden-disk-high"
  alarm_description   = "Bitwarden EC2 root filesystem usage exceeded 80% for 10 minutes."
  namespace           = "CWAgent"
  metric_name         = "disk_used_percent"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "missing"
  alarm_actions       = local.alarm_sns_actions
  ok_actions          = local.alarm_sns_actions

  dimensions = {
    InstanceId = var.bitwarden_instance_id
    path       = "/"
  }
}

resource "aws_cloudwatch_metric_alarm" "alb_5xx_errors" {
  count = var.enable_alb_monitoring ? 1 : 0

  alarm_name          = "${var.name_prefix}-alb-5xx-errors"
  alarm_description   = "Combined ALB and Bitwarden target 5xx errors reached 5 or more in 5 minutes."
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_sns_actions
  ok_actions          = local.alarm_sns_actions

  metric_query {
    id          = "e1"
    expression  = "FILL(m1, 0) + FILL(m2, 0)"
    label       = "Combined 5xx Errors"
    return_data = true
  }

  metric_query {
    id          = "m1"
    return_data = false

    metric {
      metric_name = "HTTPCode_ELB_5XX_Count"
      namespace   = "AWS/ApplicationELB"
      period      = 300
      stat        = "Sum"

      dimensions = {
        LoadBalancer = var.alb_arn_suffix
      }
    }
  }

  metric_query {
    id          = "m2"
    return_data = false

    metric {
      metric_name = "HTTPCode_Target_5XX_Count"
      namespace   = "AWS/ApplicationELB"
      period      = 300
      stat        = "Sum"

      dimensions = {
        LoadBalancer = var.alb_arn_suffix
      }
    }
  }

  lifecycle {
    precondition {
      condition     = var.alb_arn_suffix != null && var.alb_arn_suffix != ""
      error_message = "alb_arn_suffix must be provided when enable_alb_monitoring is true."
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "alb_healthy_hosts_low" {
  count = var.enable_alb_monitoring && var.enable_healthy_host_alarm ? 1 : 0

  alarm_name          = "${var.name_prefix}-alb-healthy-hosts-low"
  alarm_description   = "Bitwarden ALB target group has fewer than 1 healthy host for 5 consecutive minutes."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HealthyHostCount"
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 5
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_sns_actions
  ok_actions          = local.alarm_sns_actions

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
    TargetGroup  = var.target_group_arn_suffix
  }

  lifecycle {
    precondition {
      condition     = var.alb_arn_suffix != null && var.alb_arn_suffix != "" && var.target_group_arn_suffix != null && var.target_group_arn_suffix != ""
      error_message = "Both alb_arn_suffix and target_group_arn_suffix must be provided when enable_alb_monitoring and enable_healthy_host_alarm are true."
    }
  }
}

# CloudWatch Anomaly Detection on Bitwarden NetworkIn (lecture 8).
resource "aws_cloudwatch_metric_alarm" "bitwarden_network_in_anomaly" {
  alarm_name          = "${var.name_prefix}-bitwarden-network-in-anomaly"
  alarm_description   = "Bitwarden EC2 NetworkIn exceeded its CloudWatch Anomaly Detection upper band for 10 minutes."
  evaluation_periods  = 2
  comparison_operator = "GreaterThanUpperThreshold"
  threshold_metric_id = "ad1"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_sns_actions

  metric_query {
    id          = "ad1"
    expression  = "ANOMALY_DETECTION_BAND(m1, 2)"
    label       = "NetworkIn Expected Band"
    return_data = true
  }

  metric_query {
    id          = "m1"
    return_data = true

    metric {
      metric_name = "NetworkIn"
      namespace   = "AWS/EC2"
      period      = 300
      stat        = "Sum"

      dimensions = {
        InstanceId = var.bitwarden_instance_id
      }
    }
  }
}

# Automatic EC2 recovery for the fck-nat instance if underlying AWS hardware fails.
# Because fck-nat is the sole egress path for Bitwarden SSM connectivity, auto-recovery protects manageability.
resource "aws_cloudwatch_metric_alarm" "nat_system_status_recover" {
  alarm_name          = "${var.name_prefix}-nat-system-status-recover"
  alarm_description   = var.enable_nat_recovery_action ? "fck-nat instance failed EC2 system status checks; triggering automatic EC2 recovery." : "fck-nat instance failed EC2 system status checks."
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed_System"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "missing"
  alarm_actions = concat(
    var.enable_nat_recovery_action ? ["arn:${local.partition}:automate:${local.region}:ec2:recover"] : [],
    local.alarm_sns_actions,
  )

  dimensions = {
    InstanceId = var.nat_instance_id
  }
}

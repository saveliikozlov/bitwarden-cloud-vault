# Single CloudWatch Dashboard within the AWS Free Tier (3 dashboards free, up to 50 metrics each).
# Combines EC2 compute/memory/disk, NetworkIn anomaly band, ALB latency/errors/health, NAT status,
# rejected VPC Flow Logs insights, and operational alarm states.

locals {
  alarm_arns_for_widget = concat(
    [
      aws_cloudwatch_metric_alarm.bitwarden_cpu_high.arn,
      aws_cloudwatch_metric_alarm.bitwarden_disk_high.arn,
      aws_cloudwatch_metric_alarm.bitwarden_network_in_anomaly.arn,
      aws_cloudwatch_metric_alarm.nat_system_status_recover.arn,
    ],
    var.enable_alb_monitoring ? [
      aws_cloudwatch_metric_alarm.alb_5xx_errors[0].arn,
    ] : [],
    var.enable_alb_monitoring && var.enable_healthy_host_alarm ? [
      aws_cloudwatch_metric_alarm.alb_healthy_hosts_low[0].arn,
    ] : [],
  )

  base_widgets = [
    {
      type   = "alarm"
      x      = 0
      y      = 0
      width  = 24
      height = 3
      properties = {
        title  = "Operational Alarm Status"
        alarms = local.alarm_arns_for_widget
      }
    },
    {
      type   = "metric"
      x      = 0
      y      = 3
      width  = 12
      height = 6
      properties = {
        title  = "Bitwarden EC2 CPU, Memory, Root Disk, and CPU Credits"
        region = local.region
        view   = "timeSeries"
        stat   = "Average"
        period = 300
        yAxis = {
          left  = { min = 0, max = 100, label = "%" }
          right = { min = 0, label = "Credits" }
        }
        metrics = [
          ["AWS/EC2", "CPUUtilization", "InstanceId", var.bitwarden_instance_id, { label = "CPU %" }],
          ["CWAgent", "mem_used_percent", "InstanceId", var.bitwarden_instance_id, { label = "Memory %" }],
          ["CWAgent", "disk_used_percent", "InstanceId", var.bitwarden_instance_id, "path", "/", { label = "Root Disk %" }],
          ["AWS/EC2", "CPUCreditBalance", "InstanceId", var.bitwarden_instance_id, { stat = "Minimum", yAxis = "right", label = "CPU Credit Balance" }],
        ]
      }
    },
    {
      type   = "metric"
      x      = 12
      y      = 3
      width  = 12
      height = 6
      properties = {
        title  = "Bitwarden NetworkIn with Anomaly Detection Band"
        region = local.region
        view   = "timeSeries"
        period = 300
        metrics = [
          ["AWS/EC2", "NetworkIn", "InstanceId", var.bitwarden_instance_id, { id = "m1", stat = "Sum", label = "NetworkIn Bytes" }],
          [{ expression = "ANOMALY_DETECTION_BAND(m1, 2)", id = "ad1", label = "Expected Band" }],
        ]
      }
    },
    {
      type   = "metric"
      x      = 0
      y      = 9
      width  = 12
      height = 6
      properties = {
        title  = "fck-nat Instance CPU, Credits, and System Status"
        region = local.region
        view   = "timeSeries"
        period = 300
        yAxis = {
          left  = { min = 0, label = "CPU % / Credits" }
          right = { min = 0, max = 1, label = "Failed (0/1)" }
        }
        metrics = [
          ["AWS/EC2", "CPUUtilization", "InstanceId", var.nat_instance_id, { stat = "Average", label = "NAT CPU %" }],
          ["AWS/EC2", "CPUCreditBalance", "InstanceId", var.nat_instance_id, { stat = "Minimum", label = "NAT CPU Credits" }],
          ["AWS/EC2", "StatusCheckFailed_System", "InstanceId", var.nat_instance_id, { stat = "Maximum", yAxis = "right", label = "System Check Failed" }],
        ]
      }
    },
    {
      type   = "log"
      x      = 12
      y      = 9
      width  = 12
      height = 6
      properties = {
        title  = "VPC Flow Logs Top Rejected Traffic"
        region = local.region
        view   = "table"
        query  = "SOURCE '${aws_cloudwatch_log_group.vpc_flow_logs.name}' | fields @timestamp, srcAddr, dstPort, protocol | filter action = 'REJECT' | stats count(*) as rejectedCount by srcAddr, dstPort | sort rejectedCount desc | limit 15"
      }
    },
  ]

  alb_errors_widgets = [
    for _ in(var.enable_alb_monitoring ? [1] : []) : {
      type   = "metric"
      x      = 0
      y      = 15
      width  = 12
      height = 6
      properties = {
        title  = "ALB Requests, 4xx, and 5xx Errors"
        region = local.region
        view   = "timeSeries"
        stat   = "Sum"
        period = 300
        metrics = [
          ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix, { label = "Requests" }],
          ["AWS/ApplicationELB", "HTTPCode_ELB_4XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "ALB 4xx" }],
          ["AWS/ApplicationELB", "HTTPCode_Target_4XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "Target 4xx" }],
          ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "ALB 5xx" }],
          ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "Target 5xx" }],
        ]
      }
    }
  ]

  alb_latency_widgets = [
    for _ in(var.enable_alb_monitoring ? [1] : []) : {
      type   = "metric"
      x      = 12
      y      = 15
      width  = 12
      height = 6
      properties = {
        title  = "ALB Latency and Healthy Targets"
        region = local.region
        view   = "timeSeries"
        period = 300
        yAxis = {
          left  = { min = 0, label = "Seconds" }
          right = { min = 0, label = "Hosts" }
        }
        metrics = [
          ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p95", label = "Response Time p95 (s)" }],
          ["AWS/ApplicationELB", "HealthyHostCount", "LoadBalancer", var.alb_arn_suffix, "TargetGroup", var.target_group_arn_suffix, { stat = "Minimum", yAxis = "right", label = "Healthy Hosts" }],
        ]
      }
    }
  ]
}

resource "aws_cloudwatch_dashboard" "ops" {
  dashboard_name = "${var.name_prefix}-ops-dashboard"
  dashboard_body = jsonencode({
    widgets = concat(local.base_widgets, local.alb_errors_widgets, local.alb_latency_widgets)
  })
}

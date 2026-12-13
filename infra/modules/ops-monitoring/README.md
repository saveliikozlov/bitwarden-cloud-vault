# Operational monitoring module

Owner is Ops and Support.

This module configures operational telemetry, host log collection, FinOps cost alerts, and NAT auto-recovery within AWS Free Tier and the 50 USD course budget:

- `REJECT`-only VPC Flow Logs with 1-minute aggregation write to `/bitwarden/vpc-flow-logs`, encrypted with the shared CMK when enabled and bounded to 14-day retention. In Learner Lab, the root wiring uses `LabRole` only if `LabRole` trusts `vpc-flow-logs.amazonaws.com`, and standard AWS accounts create `BitwardenVpcFlowLogsRole`.
- Pre-created 14-day CloudWatch Log Groups `/bitwarden/os-auth` and `/bitwarden/app` pair with SSM Parameter Store configuration `AmazonCloudWatch-SecurityConfig`. A single ordered SSM Command document `${var.name_prefix}-cwagent` waits for `cloud-init`, installs or updates `AmazonCloudWatchAgent` in place, and applies the SSM configuration on a daily `rate(1 day)` State Manager schedule and on every parameter version update.
- CloudWatch Agent runs as `root` and collects `mem_used_percent`, root `disk_used_percent`, Amazon Linux 2023 `/var/log/secure`, Bitwarden Lite log files `/opt/bitwarden/logs/identity.log`, `/opt/bitwarden/logs/api.log`, `/opt/bitwarden/logs/nginx/access.log`, and `/opt/bitwarden/logs/nginx/error.log`, plus Docker JSON container logs as a startup fallback. Terraform enforces log group retention so the agent never calls `logs:PutRetentionPolicy`.
- Six CloudWatch Alarms total 9 alarm metrics, staying within the 10-metric AWS Free Tier alongside the 1 remediation alarm in `security-monitoring`. These cover Bitwarden CPU over 80%, root disk over 80%, combined ALB and target 5xx errors, ALB `HealthyHostCount` below 1 for 5 minutes when `enable_healthy_host_alarm` is true, CloudWatch Anomaly Detection on Bitwarden `NetworkIn`, and `StatusCheckFailed_System` auto-recovery on the `fck-nat` instance.
- One CloudWatch Dashboard shows alarm status, Bitwarden CPU, memory, disk, and `CPUCreditBalance`, the `NetworkIn` anomaly band, NAT CPU, credits, and system status, top rejected VPC Flow Logs queries, and ALB requests, 4xx, 5xx, p95 latency, and healthy host metrics.
- An optional AWS Budgets monthly cost alert threshold behind `enable_budgets` measures gross spend with `include_credit = false` and `include_refund = false`, sending email alerts at 50% actual, 90% actual, and 90% forecasted spend.

## Operational notes

- **App Developer container volume.** Mount `/opt/bitwarden/logs:/var/log/bitwarden` in the Bitwarden Lite Compose configuration so CloudWatch Agent tails `identity.log`, `api.log`, `nginx/access.log`, and `nginx/error.log`. Confirm Bitwarden writes structured JSON logs where required.
- **First apply and rollout.** Keep `bitwarden_deployed = false` until the ACM HTTPS listener is active and Bitwarden Lite passes health checks, then set `bitwarden_deployed = true` to enable the `HealthyHostCount` alarm.
- **Learner Lab Flow Logs check.** `infra/ops-monitoring.tf` inspects `LabRole` and skips VPC Flow Logs automatically if `vpc-flow-logs.amazonaws.com` is absent from its trust policy. After apply, verify delivery status with `aws ec2 describe-flow-logs --query 'FlowLogs[].[DeliverLogsStatus,DeliverLogsErrorMessage]'`.
- **Learner Lab NAT recovery fallback.** If AWS Academy Learner Lab denies `iam:CreateServiceLinkedRole` for EC2 alarm actions, set `enable_nat_recovery_action = false` in local `terraform.tfvars`.
- **AWS Budgets behavior.** AWS Budgets sends email alerts rather than stopping services, and monthly budgets reset on calendar month boundaries. Lower `monthly_budget_limit_usd` across multi-month spans to track remaining project funds.

## Security module coordination

- **`infra/modules/iam/github-oidc.tf`.** `DenyVaultData` currently denies `ssm:GetParameter` on `*` for `BitwardenGitHubPlanRole` and `BitwardenGitHubApplyRole`. Because Terraform reads `aws_ssm_parameter.cwagent_config` during plan and apply, scope the SSM deny to `local.secrets_arn` while keeping `secretsmanager:GetSecretValue` and `kms:Decrypt` denied on `*`.
- **`infra/modules/kms/main.tf`.** `AlertingServicesPublishToEncryptedSns` attaches `aws:SourceAccount` to `events.amazonaws.com`. AWS KMS does not support `aws:SourceAccount` for EventBridge targets publishing to CMK-encrypted SNS topics, so split `events.amazonaws.com` into a separate statement without `aws:SourceAccount`.

## Key inputs

| Name | Default | Purpose |
| --- | --- | --- |
| `name_prefix` | required | Prefix for monitoring resource names |
| `vpc_id` | required | VPC ID monitored by Flow Logs |
| `bitwarden_instance_id` | required | EC2 instance ID of the Bitwarden Lite host |
| `nat_instance_id` | required | EC2 instance ID of the `fck-nat` NAT instance |
| `enable_alb_monitoring` | `true` | Enable ALB 5xx alarm and ALB dashboard widgets |
| `enable_healthy_host_alarm` | `true` | Enable ALB `HealthyHostCount` alarm when `enable_alb_monitoring = true` |
| `alb_arn_suffix`, `target_group_arn_suffix` | `null` | ALB dimensions when `enable_alb_monitoring = true` |
| `log_retention_days` | `14` | CloudWatch Log Group retention in days |
| `kms_key_arn` | `null` | Shared CMK ARN for CloudWatch Log Groups |
| `enable_vpc_flow_logs` | `true` | Enable `REJECT`-mode VPC Flow Logs |
| `create_flow_logs_role` | `false` | Create `BitwardenVpcFlowLogsRole` in standard AWS accounts |
| `flow_logs_role_arn` | `null` | Existing Flow Logs role ARN such as `LabRole` |
| `enable_nat_recovery_action` | `true` | Attach EC2 auto-recovery action to the NAT system status alarm |
| `enable_alarm_notifications` | `false` | Send alarm actions to `alert_topic_arn` |
| `enable_budgets` | `false` | Provision AWS Budgets monthly cost alert threshold |

## Key outputs

- `vpc_flow_logs_enabled`, `vpc_flow_logs_log_group_name`, `os_auth_log_group_name`, `bitwarden_app_log_group_name`
- `cwagent_config_parameter_name`
- `dashboard_name`, `budget_name`

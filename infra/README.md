# Infrastructure as code

This directory holds the Terraform root module and child modules for deploying official Bitwarden Unified in AWS within a 50 USD total budget.

## Module ownership

| Module path | Owner role | Scope |
| --- | --- | --- |
| `infra/` root files | Ops and Support | Provider, backend, mandatory `default_tags`, shared variables, Learner Lab feature toggles |
| `infra/modules/vpc/` | Ops and Support | Custom IPv4 VPC, two Availability Zones, public and private subnets, NAT instance, S3 Gateway Endpoint, Security Groups, NACLs |
| `infra/modules/compute/` | Ops and Support | Bitwarden Unified `t3.small` EC2 instance with IMDSv2, encrypted EBS, Application Load Balancer, ACM TLS listener |
| `infra/modules/backup/` | Ops and Support | Encrypted S3 backup bucket, AWS Backup plan or EBS snapshots, SSM Maintenance Window patching |
| `infra/modules/ops-monitoring/` | Ops and Support | VPC Flow Logs, CloudWatch Agent SSM parameter config, CloudWatch Dashboard, operational alarms |
| `infra/modules/iam/` | Security Engineer | Least-privilege IAM roles, groups, permission boundary, GitHub OIDC provider, BreakGlass role, SSM Session Manager hardening |
| `infra/modules/kms/` | Security Engineer | Customer Managed KMS key with rotation, key policy with separation of duties, SSM Parameter Store `SecureString` namespace |
| `infra/modules/security-monitoring/` | Security Engineer | Multi-region CloudTrail, GuardDuty, scoped AWS Config rules, EventBridge security alerts, automated remediation |

## AWS Academy Learner Lab mode

By default, `use_learner_lab` is `true` and `aws_region` is `us-east-1`. In this mode, Terraform uses pre-created `LabRole` and `LabInstanceProfile` and keeps restricted resources behind feature flags (`enable_iam_management`, `enable_kms_cmk`, `enable_aws_config`, `enable_guardduty`, `enable_budgets`). On a standard AWS account, set `use_learner_lab = false` and enable the feature flags in your local `terraform.tfvars`.

## Local validation commands

Run these commands from `infra/` before opening a pull request:

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
trivy config .
checkov -d .
gitleaks detect --source .. --no-git
```

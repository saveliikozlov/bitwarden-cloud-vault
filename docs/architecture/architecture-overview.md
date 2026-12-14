# Cloud infrastructure architecture overview

Owner: Ops and Support (Savelii Kozlov), with Security Engineer (Alina Myshkovska) and App Developer (Hanna Halka).

This document describes the AWS infrastructure architecture for deploying official self-hosted Bitwarden Lite in a single AWS account in `us-east-1` within a hard 50 USD total project budget. Companion documents cover application internals in [app-architecture.md](app-architecture.md), functional requirements in [functional-requirements.md](../requirements/functional-requirements.md), access policies in [iam-rbac-matrix.md](../../security/iam-rbac-matrix.md), threats in [threat-model-and-risk-register.md](../../security/threat-model-and-risk-register.md), and enterprise multi-account scaling in [enterprise-scaling-and-compliance.md](../../security/enterprise-scaling-and-compliance.md).

## 1. Architecture diagram

![AWS Infrastructure Architecture](infra-architecture.png)

Editable diagrams.net source: [infra-architecture.drawio](infra-architecture.drawio).

## 2. Architectural goals and key trade-offs

The system must run official self-hosted Bitwarden with public HTTPS, SMTP email delivery, automated backups, centralized monitoring, and defense-in-depth security without exceeding 50 USD total spend. Every major design choice balances security rigor against that budget cap:

| Decision | Selected design | Alternative rejected | Reason |
| --- | --- | --- | --- |
| Bitwarden distribution | Official Bitwarden Lite (`ghcr.io/bitwarden/lite`, single container, SQLite) on `t3.small` | Standard 11-container stack with MSSQL on `t3.medium` | Cuts compute cost from ~30.37 USD/month to ~14.98 USD/month, speeds restarts after 4-hour Learner Lab pauses, and simplifies SQLite backup and restore. |
| Private egress | EC2 NAT instance `t4g.nano` running official `fck-nat` AL2023 AMI (~7.39 USD/month with EBS and EIP) | Managed AWS NAT Gateway (~36.50 USD/month) | Saves ~29.11 USD/month while keeping the Bitwarden host in a private subnet with no public IPv4. |
| S3 traffic path | Free S3 Gateway VPC Endpoint with account-scoped endpoint policy | Routing S3 backups, CloudTrail, and AL2023 repos through NAT | Keeps backup and package traffic on the AWS backbone at 0 USD and avoids NAT data processing load. |
| DNS and public TLS | Namecheap domain (`vault.sgoat.me`) with free DNS-validated ACM certificate and DNS CAA record | Route 53 Hosted Zone or self-signed TLS | Bitwarden browser extensions require publicly trusted HTTPS; Namecheap plus ACM costs 0 USD and saves 0.50 USD/month on Route 53. |
| ALB cost control | Toggleable `enable_alb` variable in Terraform | Leaving ALB running 24/7 for 30 days | ALB plus two public IPv4 addresses cost ~0.79 USD/day (~23.70 USD/30 days); pausing between active days keeps total cost well below 50 USD. |
| High availability | Single EC2 instance in `private-app-az1` with automated daily backups | Multi-AZ active-active compute with RDS | Fits the 50 USD MVP budget; availability recovery relies on automated S3 and EBS backups within the 1-hour RTO target. |

## 3. Network architecture and segmentation

All networking lives in `infra/modules/vpc/` as a custom IPv4-only VPC (`10.10.0.0/16`) across two Availability Zones (`us-east-1a` and `us-east-1b`). IPv6 is disabled because the workload has no IPv6 requirement. Both the VPC default security group and default route table are stripped of all rules so no resource can inherit permissive defaults.

### Subnet layout

| Subnet | CIDR | AZ | Public IP on launch | Purpose |
| --- | --- | --- | --- | --- |
| `bitwarden-prod-public-az1` | `10.10.1.0/24` | `us-east-1a` | Disabled | ALB node 1 and `fck-nat` NAT instance with Elastic IP |
| `bitwarden-prod-public-az2` | `10.10.2.0/24` | `us-east-1b` | Disabled | ALB node 2 for two-AZ ALB requirement |
| `bitwarden-prod-private-app-az1` | `10.10.11.0/24` | `us-east-1a` | Disabled | Bitwarden Lite EC2 host (`t3.small`, no public IP) |
| `bitwarden-prod-private-app-az2` | `10.10.12.0/24` | `us-east-1b` | Disabled | Standby private tier for two-AZ symmetry |

### Defense-in-depth traffic filtering

Traffic passes through four independent layers:

1. **External DNS and ALB TLS termination.** Namecheap points `vault.sgoat.me` via CNAME to the internet-facing ALB and publishes `0 issue "amazon.com"` as a zone-apex CAA record. Port 80 returns a permanent `301` redirect to HTTPS port 443. Port 443 enforces `ELBSecurityPolicy-TLS13-1-2-2021-06` and `drop_invalid_header_fields = true`.
2. **Security Group chaining.** `sg-alb` accepts TCP 443 and TCP 80 only from approved `allowed_cidrs` and sends TCP 8080 only to `sg-bitwarden`. `sg-bitwarden` accepts TCP 8080 only from `sg-alb` and allows outbound HTTPS 443, SMTP 587, NTP 123, and VPC DNS 53 to `10.10.0.2/32`. `sg-nat` accepts forwarding traffic on TCP 443 and TCP 587 only from `sg-bitwarden`. No Security Group permits TCP 22 or TCP 3389.
3. **Stateless Network ACLs.** Custom `nacl-public` and `nacl-private` explicitly deny inbound TCP 22 and TCP 3389 before allowing ALB ports, backend port 8080, NAT forwarding, and ephemeral return ports `1024-65535`.
4. **S3 Gateway VPC Endpoint.** Attached to both private and public route tables with an endpoint policy that denies `aws:SecureTransport = false`, restricts writes to this AWS account via `aws:PrincipalAccount` and `aws:ResourceAccount`, and limits external reads to official regional AWS package and agent buckets.

Administrative host access uses AWS Systems Manager Session Manager exclusively. There is no SSH key pair, no port 22 rule, and no bastion host.

## 4. Compute and host hardening

The Bitwarden host is defined in `infra/modules/compute/`:

- **Instance sizing and credits.** Single `t3.small` running the latest standard Amazon Linux 2023 AMI with `cpu_credits = "standard"` to prevent surplus credit charges, `ebs_optimized = true`, and an encrypted 20 GiB `gp3` root EBS volume tagged `Backup = "true"`.
- **IMDSv2 and local user isolation.** Instance metadata requires IMDSv2 (`http_tokens = "required"`) with `http_put_response_hop_limit = 1`, which stops Docker containers from querying host IAM credentials. During cloud-init bootstrap (`user-data.sh.tftpl`), a persistent systemd service (`block-imds-nonroot.service`) installs an `iptables` rule rejecting traffic to `169.254.169.254` for all non-root local users.
- **Least-privilege OS accounts.** Bootstrap provisions locked shell accounts `bwreadonly`, `bwdev`, and `bwops`. Container directories `/opt/bitwarden/bwdata`, `/opt/bitwarden/logs`, and `/opt/bitwarden/backups` are owned by `911:911` with mode `0700` so human shell users cannot read vault files. Instead of adding `bwops` to the root-equivalent `docker` group, `/etc/sudoers.d/bwops` grants passwordless sudo only for `/usr/local/sbin/bitwarden-ops {start|stop|restart|status|logs}`.
- **Pinned container supply chain.** Docker Compose `v2.40.3` is downloaded and verified against its SHA-256 checksum during bootstrap. Docker uses bounded `json-file` log rotation (`10m` x 3 files). Bitwarden Lite is pinned in `app/docker-compose.yml` by both tag and SHA-256 digest (`ghcr.io/bitwarden/lite:2026.11.3@sha256:6cbb03e10bf4ec85e92bc3fa39e94d9e90e8ea7cdd68e427340c67c50441e8a9`).

## 5. Shared responsibility and Well-Architected Security Pillar

### Shared responsibility matrix

| Layer | Owner | Concrete controls in this project |
| --- | --- | --- |
| Physical facilities, hypervisor, managed AWS service planes | AWS (ISO 27001 attested via AWS Artifact) | Data center security, EC2 Nitro hypervisor, managed S3, KMS, ACM, CloudTrail, GuardDuty, Config, and SSM backends. |
| Cloud network, IAM, encryption, logging, backups, and host OS | Customer Ops and Security (Terraform `infra/` and `security/`) | Custom VPC, SG chaining, NACLs, ACM TLS 1.3, KMS CMK `alias/bitwarden-prod`, SSM patching, CloudWatch Agent, CloudTrail, GuardDuty, Config, EventBridge auto-remediation, and S3/EBS backups. |
| Bitwarden container, runtime config, SMTP, and RBAC | Customer App Developer (`app/` and Bitwarden admin) | Digest-pinned Bitwarden Lite image, atomic `0600` `.env` from SSM `SecureString`, STARTTLS on port 587, organization collections, access revocation, and container update procedure. |
| Master passwords, TOTP seeds, and client-side vault items | End users | Zero-knowledge client-side encryption, strong master passwords, TOTP MFA on all accounts, and synthetic-only test data. |

### AWS Well-Architected Security Pillar alignment

1. **Strong identity foundation.** No policies on IAM users, MFA-gated short-lived STS roles, `BitwardenDevBoundary`, GitHub OIDC without static keys, and `BreakGlassRole` with instant alerts (`infra/modules/iam/`).
2. **Traceability.** Multi-region CloudTrail with log file validation, AWS Config recording 6 scoped resource types, CloudWatch Logs for OS auth and Bitwarden app logs, and ALB access logs in S3.
3. **Security at all layers.** DNS CAA, ACM TLS 1.3, ALB invalid-header dropping, SG chaining, NACLs, private subnet isolation, IMDSv2 hop limit 1, non-root IMDS iptables block, and restricted `bitwarden-ops` sudo wrapper.
4. **Automate security best practices.** 100% Terraform IaC with `terraform validate`, `TFLint`, `Trivy`, `Checkov`, and `Gitleaks` in GitHub Actions plus EventBridge and Lambda auto-remediation.
5. **Protect data in transit and at rest.** HTTPS everywhere, `aws:SecureTransport = false` denied on all S3 buckets, EBS encryption by default, CMK encryption (`alias/bitwarden-prod`) with yearly rotation, and Bitwarden client-side encryption.
6. **Keep people away from data.** KMS Separation of Duties prevents Key Administrators from decrypting vault backups or SSM secrets, S3 bucket policy denies `s3:DeleteObject`, and SSM Run Command deploys without interactive root shell access.
7. **Prepare for security events.** Documented [incident-response-runbook.md](../runbooks/incident-response-runbook.md) covering budget exhaustion and EC2 compromise isolation, paired with live-tested 6-second auto-remediation.

## 6. Security telemetry, compliance, and automated remediation

Defined across `infra/modules/security-monitoring/` and `infra/modules/ops-monitoring/`:

- **Audit and threat detection.** One multi-region AWS CloudTrail trail logs Management Events with file validation into a CMK-encrypted S3 bucket (`bitwarden-prod-security-logs-<account>`). Amazon GuardDuty runs its core detector at 15-minute publishing intervals with all 6 paid protection plans explicitly disabled (`S3_DATA_EVENTS`, `EKS_AUDIT_LOGS`, `EBS_MALWARE_PROTECTION`, `RDS_LOGIN_EVENTS`, `LAMBDA_NETWORK_LOGS`, `RUNTIME_MONITORING`).
- **Continuous compliance.** AWS Config records 6 resource types in `us-east-1` (`Instance`, `Volume`, `SecurityGroup`, `S3::Bucket`, `CloudTrail::Trail`, `KMS::Key`) against 6 managed rules: `encrypted-volumes`, `s3-bucket-public-read-prohibited`, `restricted-common-ports`, `cloud-trail-enabled`, `iam-password-policy`, and `required-tags`.
- **Operational telemetry.** An SSM State Manager association (`bitwarden-prod-cwagent`) waits for cloud-init completion, installs CloudWatch Agent, and applies SSM parameter `AmazonCloudWatch-SecurityConfig`. All CloudWatch Log Groups enforce 14-day retention and CMK encryption. A unified CloudWatch Dashboard (`bitwarden-prod-ops-dashboard`) displays alarm states, EC2 CPU, memory, root disk, CPU credits, `NetworkIn` anomaly band, `fck-nat` health, and ALB requests, errors, latency, and healthy targets.
- **Automated remediation.** EventBridge watches CloudTrail events for `AuthorizeSecurityGroupIngress` and S3 public-access changes and invokes Lambda `bitwarden-prod-security-autoremediation`. The function revokes any `0.0.0.0/0` or `::/0` rule exposing ports 22 or 3389, restores all four S3 Block Public Access settings, and publishes an alert to the CMK-encrypted SNS topic `bitwarden-prod-security-alerts`.

## 7. Backup, disaster recovery, and OS patching

Defined in `infra/modules/backup/` and documented in [patching-runbook.md](../runbooks/patching-runbook.md). Recovery targets are **RPO 24 hours** and **RTO 1 hour**.

| Schedule (UTC) | Mechanism | Target and verification |
| --- | --- | --- |
| Daily 02:00 | SSM State Manager `bitwarden-prod-daily-bitwarden-s3-backup` | Python 3 online SQLite backup (`sqlite3.Connection.backup`) plus `PRAGMA integrity_check`, data-protection keys archive, `.sha256` verification, upload via S3 Gateway Endpoint to CMK-encrypted versioned S3 bucket (`DeleteObject` denied, no Cold Storage). |
| Daily 03:00 | AWS Backup `bitwarden-prod-daily-ebs-plan` | Incremental encrypted EBS snapshot of volumes tagged `Backup = "true"` with 14-day retention and no Glacier transition. |
| Sunday 04:00 | SSM Maintenance Window `bitwarden-prod-os-patching` | Single patching path using custom default AL2023 baseline (`Critical` and `Important` security updates after 3-day bake period, `RebootIfNeeded`). No duplicate Quick Setup policy. |

All backup job failures, SSM command failures, and patching window failures route through EventBridge to `bitwarden-prod-security-alerts`. Container image updates stay separate and follow [container-update-guide.md](../runbooks/container-update-guide.md).

## 8. FinOps governance and cost tagging

Terraform provider `default_tags` in `infra/providers.tf` attaches `application = "bitwarden"`, `owner = "sec312-team2"`, `environment = "prod"`, `costcenter = "sec312-bitwarden"`, and `managed_by = "terraform"` to every taggable AWS resource. Stateful resources add `Backup = "true"`.

Detailed service pricing lives in [cost-estimation.md](../finops/cost-estimation.md). Full 30-day 24/7 operation is estimated at 49.74 to 51.24 USD, which sits at the 50 USD limit; running the ALB only during active work and demo days (10 days) brings the estimate down to **34.14 to 35.64 USD**, while Learner Lab's 4-hour EC2 auto-stop reduces compute spend further. AWS Budgets (`enable_budgets = true` once `alert_email` is configured) sends email warnings at 50% actual, 90% actual, and 90% forecasted spend.

## 9. Live AWS Academy Learner Lab verification and boundaries

The complete Terraform stack (141+ base resources plus GuardDuty, AWS Config, and KMS CMK) was deployed and verified live in AWS Academy Learner Lab account `923705039655` (`us-east-1`):

| Capability | Live status in Learner Lab | Evidence and handling |
| --- | --- | --- |
| Custom VPC, subnets, SG chaining, NACLs, `fck-nat`, S3 Gateway Endpoint | Verified live | `vpc-04fa6a612dce39a3f` deployed cleanly; `nat.tf` ignores post-EIP `associate_public_ip_address` drift. |
| ALB, ACM public TLS 1.3, Namecheap CNAME and CAA | Verified live | `vault.sgoat.me` issued in ACM; `http://` returns `301` to `https://`; `openssl s_client` confirms `TLSv1.3` and `Verification: OK`. |
| EC2 bootstrap, Docker Compose `v2.40.3`, non-root IMDS block, `bwops` sudo wrapper | Verified live | SSM online, `/var/lib/bitwarden-bootstrap-complete` present, `bwops` blocked from `169.254.169.254`, `sudo /usr/local/sbin/bitwarden-ops status` succeeds. |
| KMS CMK `alias/bitwarden-prod` with Separation of Duties | Verified live | Created with annual rotation; encrypts S3 backup and log buckets, CloudTrail, Config, SNS, and all 4 CloudWatch Log Groups. |
| Multi-region CloudTrail, GuardDuty, CloudWatch Agent, Dashboard | Verified live | CloudTrail `IsLogging: true`; GuardDuty detector active with 6 paid plans disabled; `CWAgent` publishing `mem_used_percent` and `disk_used_percent`. |
| EventBridge and Lambda auto-remediation | Verified live | Test TCP 22 rule from `0.0.0.0/0` revoked automatically in 6 seconds with `Errors = 0`. |
| AWS Backup and SSM Patch Manager | Verified live | Vault and daily plan active; manual `AWS-RunPatchBaseline` scan reported `87 installed, 0 missing, 0 failed`. |
| AWS Config (6 managed rules) and AWS Budgets | Verified live | Recorder, delivery channel, and 6 rules active (`cloud-trail-enabled`, `encrypted-volumes`, `s3-bucket-public-read-prohibited` compliant; only pre-existing Default VPC SG lacks tags). Learner Lab denies `iam:TagRole` on the Config SLR during creation, handled by untainting once `AWSServiceRoleForConfig` exists. Budgets write permission verified allowed. |
| S3 bucket creation via CloudFormation workaround | Verified live | Learner Lab SCP blocks `s3:GetBucketObjectLockConfiguration`; bare S3 buckets created via CloudFormation stacks and hardened by Terraform. |
| Custom IAM roles, OIDC, permission boundaries, account password policy | Blocked by Learner Lab | `enable_iam_management = false` uses `LabRole` and `LabInstanceProfile`; full `infra/modules/iam/` code is validated and scanned on every PR in CI. |
| VPC Flow Logs to CloudWatch Logs | Blocked by `LabRole` trust policy | `LabRole` does not trust `vpc-flow-logs.amazonaws.com`; `infra/ops-monitoring.tf` detects this automatically and skips cleanly. |
| VPC Reachability Analyzer execution | Blocked by Learner Lab | Path creation succeeds, but `StartNetworkInsightsAnalysis` fails with `tiros:CreateQuery` denied. |

For enterprise production beyond a single student account, [enterprise-scaling-and-compliance.md](../../security/enterprise-scaling-and-compliance.md) defines the 6-account AWS Security Reference Architecture under AWS Organizations, Control Tower, Account Factory for Terraform, and four ready-to-attach SCP templates in `security/scp-templates/`.

## 10. CI/CD and governance

Direct pushes to `main` are blocked by branch protection requiring a pull request, peer approval, and `.github/CODEOWNERS` review by role. Every pull request runs three GitHub Actions jobs in `.github/workflows/ci.yml` with all third-party actions pinned by full commit SHA:

1. **Terraform validation.** `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`, and `TFLint`.
2. **Security scanning.** `Trivy config` (`HIGH,CRITICAL`), `Checkov`, and `Gitleaks` across full Git history.
3. **Trivy image.** Scans the pinned `ghcr.io/bitwarden/lite` image with `--scanners vuln --platform linux/amd64` and a time-bounded `.trivyignore` exception (`CVE-2026-140044`, unused BusyBox `httpd`, expires `2027-01-31`).

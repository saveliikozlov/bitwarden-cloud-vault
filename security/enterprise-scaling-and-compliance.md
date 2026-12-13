# Enterprise scaling and compliance

How the single-account MVP maps to security frameworks, and how it would grow into a multi-account enterprise setup.

## 1. Control mapping

### NIST Cybersecurity Framework (5 functions)

| Function | What we implemented | Where |
| --- | --- | --- |
| **Identify** | Asset inventory and risk register; mandatory tags (`application`, `owner`, `environment`, `costcenter`) enforced by `default_tags` and the Config rule `required-tags`; access matrix | `security/threat-model-and-risk-register.md`, `security/iam-rbac-matrix.md`, `infra/providers.tf` |
| **Protect** | MFA-only short-lived roles, permission boundary, KMS CMK with rotation and separation of duties, S3 Block Public Access, deny non-TLS and deletion, secrets in SSM `SecureString`, Session Manager instead of SSH, EBS encryption by default | `infra/modules/iam/`, `infra/modules/kms/`, `infra/modules/security-monitoring/log-bucket.tf` |
| **Detect** | Multi-region CloudTrail with log file validation, GuardDuty, AWS Config with 6 rules, EventBridge alerts for root, BreakGlass, GuardDuty 7+, telemetry tampering | `infra/modules/security-monitoring/` |
| **Respond** | Auto-remediation Lambda (open SSH/RDP, public S3), SNS alerting, incident response runbook with EC2 isolation | `remediation.tf`, `docs/runbooks/incident-response-runbook.md` |
| **Recover** | Encrypted S3 backups, documented restore test, rebuild-not-clean policy | Ops backup module and runbook |

### CIS AWS Foundations Benchmark (selected controls)

| CIS control | Status | Implementation |
| --- | --- | --- |
| 1.7 Eliminate use of the root user | ✅ | EventBridge alert on any root activity |
| 1.8-1.9 Password policy, length >= 14, reuse prevention | ✅ code / ⚠️ Lab | `aws_iam_account_password_policy`, Config `iam-password-policy` |
| 1.10 MFA for console users | ✅ | Roles require MFA; self-service MFA policy denies everything else without MFA |
| 1.15 Permissions only through groups | ✅ | Users get nothing directly; groups carry only managed policies |
| 1.16 No full `*:*` admin policies attached | ✅ | Only `BreakGlassRole`, capped by a boundary |
| 2.1.1-2.1.4 S3 encryption, TLS only, Block Public Access | ✅ | Log bucket config and auto-remediation |
| 2.2.1 EBS encryption by default | ✅ | `aws_ebs_encryption_by_default` |
| 3.1 CloudTrail enabled in all regions | ✅ | Multi-region trail |
| 3.2 CloudTrail log file validation | ✅ | `enable_log_file_validation = true` |
| 3.5 AWS Config enabled | ✅ (scoped) | Recorder in `us-east-1`, 6 resource types |
| 3.7 CloudTrail logs encrypted with KMS CMK | ✅ | `kms_key_id` on the trail |
| 3.8 KMS key rotation | ✅ | `enable_key_rotation = true` |
| 4.x Monitoring of unauthorized API calls, root use, CloudTrail and SG changes | ✅ | EventBridge rules instead of metric filters |
| 5.2 No security group allows 0.0.0.0/0 to admin ports | ✅ | Auto-remediation + Config `restricted-common-ports` |

### GDPR

| Article | How it applies |
| --- | --- |
| Art. 5(1)(f), 32 Integrity, confidentiality, security of processing | Client-side vault encryption by Bitwarden, KMS encryption at rest, TLS in transit, least privilege, logging |
| Art. 25 Data protection by design and by default | Infrastructure as code with security defaults; secrets never in Terraform state |
| Art. 30 Records of processing | CloudTrail and Config history, retained 90 days |
| Art. 33 Breach notification within 72 hours | Alerting within seconds to minutes, incident runbook with timeline |
| Art. 17 Right to erasure, and end of service | **Crypto-shredding**: backups and secrets are encrypted with the single CMK. Scheduling its deletion (7-day window) makes every copy unreadable, including backups we cannot enumerate. Data in the live vault is deleted through Bitwarden itself. |
| Art. 44+ International transfers | Data stays in `us-east-1` because of the Learner Lab; a real EU deployment would pin `eu-central-1` through `DenyUnsupportedRegions` |

### ISO/IEC 27001

AWS holds ISO 27001 certification for the underlying infrastructure (reports in **AWS Artifact**). This covers only the physical and platform layer of the shared responsibility model. Our controls above are what the customer layer would bring into an ISMS; the project itself is not certified.

## 2. Target multi-account architecture (AWS Security Reference Architecture)

In production, one account per trust boundary. Six accounts under AWS Organizations:

```
Management account (Organizations, billing, SCPs; no workloads)
├── Security OU
│   ├── Security Tooling  - delegated admin for GuardDuty, Security Hub, Config aggregator, IAM Access Analyzer, Detective
│   └── Log Archive       - organization CloudTrail and Config buckets, Object Lock, read-only for everyone
├── Infrastructure OU
│   └── Network           - Transit Gateway, egress inspection, shared Route 53
├── Workloads OU
│   ├── Bitwarden-Prod    - this project's resources
│   └── Bitwarden-Dev     - same Terraform with environment = dev
└── (Sandbox / Suspended OUs as needed)
```

| Account | Why separate |
| --- | --- |
| Management | Compromise of a workload must never reach Organizations or billing |
| Log Archive | Attackers in a workload account cannot delete or alter the audit trail |
| Security Tooling | Security team works across accounts without access to workload data |
| Network | Central egress control and inspection |
| Bitwarden-Prod / Dev | Blast radius per environment; developers get broad rights only in Dev |

## 3. Rollout plan

1. **AWS Organizations**: create the organization from a new management account, enable all features, create the OUs above.
2. **AWS Control Tower**: set up the landing zone; it creates Log Archive and Audit (Security Tooling) accounts, an organization trail and baseline guardrails. Use **IAM Identity Center** instead of IAM users, with permission sets that mirror our three team roles.
3. **Account Factory for Terraform (AFT)**: request new accounts through a Git pull request; account customizations apply our `iam`, `kms` and `security-monitoring` modules to every new account automatically.
4. **Delegated administration**: GuardDuty, Security Hub (CIS and AWS Foundational Best Practices standards), Config aggregator and Access Analyzer delegated to Security Tooling. Our per-account EventBridge rules become an organization-wide rule into one SNS topic.
5. **SCPs**: attach the four templates below.
6. **AWS Audit Manager**: enable the CIS and GDPR frameworks to collect evidence continuously from Config, CloudTrail and Security Hub for audits.
7. **Log Archive hardening**: S3 Object Lock in Compliance mode with 1-year retention for the organization trail (not possible in our temporary student account).
8. **Bitwarden Enterprise organization**: replace the free organization (2 members, 2 collections) with an Enterprise license to get SSO (for example with IAM Identity Center as the SAML identity provider), groups, Admin and custom roles, event logs, and enforced policies (two-step login, master password strength, no personal vault export).

## 4. Service Control Policies

Templates in `security/scp-templates/`. SCPs never grant permissions; they set the maximum for every principal in an account, including the account root.

| File | Purpose | Notes |
| --- | --- | --- |
| `DenyLeaveOrganization.json` | A compromised account cannot escape organization guardrails and logging | Attach at the root |
| `DenyUnsupportedRegions.json` | Everything outside `us-east-1` and `us-west-2` is denied | `NotAction` exempts global services (IAM, STS, CloudFront, Route 53, billing). `BreakGlassRole` and Control Tower are exempt. |
| `DenyIfNoMFAExceptMFASetupAndServiceCalls.json` | Humans without MFA can only set up MFA | `NotAction` keeps MFA setup working; `aws:ViaAWSService = false` stops it from breaking calls that AWS services make on the user's behalf; workload and service-linked roles are excluded because they never carry MFA |
| `DenyDisablingSecurityTelemetry.json` | Nobody can stop CloudTrail, GuardDuty, Config, Flow Logs or Security Hub | Only the Control Tower execution role is exempt |

### How the MVP reproduces SCPs inside one account

Learner Lab has no Organizations access, so the same intent is enforced with IAM:

| SCP | Single-account equivalent |
| --- | --- |
| DenyLeaveOrganization | `organizations:LeaveOrganization` in the explicit deny of `BitwardenCiApplyIam` |
| DenyUnsupportedRegions | `aws_region` validation in `variables.tf`; Config and GuardDuty deployed only in `us-east-1` |
| DenyIfNoMFA... | MFA conditions in every human role trust policy plus `BitwardenSelfServiceMfa` (same `NotAction` + `BoolIfExists` pattern) |
| DenyDisablingSecurityTelemetry | Explicit denies in `BitwardenCiApplyIam` and `BitwardenBreakGlassGuardrails`, plus EventBridge alert `security-telemetry-tampering` |

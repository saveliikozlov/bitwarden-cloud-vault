# IAM and RBAC access matrix

Owner: Security Engineer. Source of truth for the policies in `infra/modules/iam/`, `infra/modules/kms/` and the Bitwarden organization setup.

## Principles

- **No permissions on IAM users.** Users belong to a group whose only right is `sts:AssumeRole` into one team role with MFA. No inline policies on groups (CIS, lecture 4).
- **Short-lived credentials only.** Team roles last at most 1 hour and require MFA used within the last hour. CI uses GitHub OIDC tokens, never static keys.
- **No `"Action": "*"` with `"Resource": "*"` in our own policies.** The only full-admin grant is the AWS-managed `AdministratorAccess` on `BreakGlassRole`, capped by a permission boundary.
- **KMS separation of duties.** The people who manage the key cannot decrypt vault data. The workloads that decrypt data cannot change the key.
- **Defense in depth for the developer.** `BitwardenDevBoundary` caps `BitwardenDevRole`, so a later mistake (for example attaching `AdministratorAccess`) still cannot widen it.

## AWS roles

| Principal | Who / what uses it | How it is assumed | Session |
| --- | --- | --- | --- |
| `BitwardenOpsRole` | Ops and Support (Savelii) | Group `BitwardenOps`, MFA | 1 h |
| `BitwardenDevRole` | App Developer (Hanna) | Group `BitwardenDevs`, MFA, boundary `BitwardenDevBoundary` | 1 h |
| `BitwardenSecurityRole` | Security Engineer (Alina) | Group `BitwardenSecurity`, MFA | 1 h |
| `BitwardenEc2Role` | Bitwarden EC2 host | Instance profile | Automatic rotation |
| `BitwardenRemediationRole` | Auto-remediation Lambda | Lambda service, `aws:SourceAccount` | Per invocation |
| `BitwardenBackupRole` | AWS Backup daily EBS snapshots | AWS Backup service, `aws:SourceAccount` | Per backup job |
| `BitwardenGitHubPlanRole` | GitHub Actions, pull requests | OIDC, `sub = repo:saveliikozlov/bitwarden-cloud-vault:pull_request` | 1 h |
| `BitwardenGitHubApplyRole` | GitHub Actions, `main` branch | OIDC, `sub = repo:saveliikozlov/bitwarden-cloud-vault:ref:refs/heads/main` | 1 h |
| `BreakGlassRole` | Emergency only | MFA within 15 min, alert on every use, boundary | 30 min by runbook (IAM minimum is 1 h) |

## Role x action matrix

Legend: ✅ allowed · ⚠️ allowed with a restriction · ❌ denied (implicitly) · ⛔ explicitly denied (cannot be overridden by any Allow)

| Action | Ops | Dev | Security | EC2 role | Remediation | GitHub plan | GitHub apply | BreakGlass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Read EC2, VPC, metrics | ✅ | ⚠️ instances, metrics | ✅ | ❌ | ⚠️ SGs only | ✅ | ✅ | ✅ |
| Start / stop / reboot Bitwarden EC2 | ⚠️ tag `application=bitwarden` | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ |
| Session Manager shell on Bitwarden EC2 | ⚠️ Run As `bwops` | ⚠️ Run As `bwdev` | ❌ | – | ❌ | ❌ | ❌ | ✅ |
| `AWS-StartSSHSession`, port forwarding | ⛔ | ⛔ | ❌ | – | ❌ | ❌ | ❌ | ✅ |
| Read Bitwarden logs (`/bitwarden/*`) | ✅ | ⚠️ `/bitwarden/app` only | ✅ | ⚠️ write only | ⚠️ own log group | ✅ | ✅ | ✅ |
| Write backups to S3 | ⚠️ via AWS Backup | ❌ | ❌ | ⚠️ PutObject only | ❌ | ❌ | ✅ | ✅ |
| Download backups | ⚠️ restore tests | ❌ | ⛔ | ❌ | ❌ | ⛔ | ⛔ | ✅ |
| Delete backups or backup bucket | ⛔ bucket policy | ⛔ | ⛔ | ⛔ | ⛔ | ⛔ | ⛔ | ⛔ bucket policy |
| Read `/bitwarden/secrets/*` | ❌ | ❌ | ⛔ | ✅ | ❌ | ⛔ | ⛔ | ✅ |
| Store a new secret value | ❌ | ❌ | ⚠️ write-only via SSM | ❌ | ❌ | ❌ | ❌ | ✅ |
| KMS: manage key policy, rotation, deletion | ❌ | ❌ | ✅ Key Administrator | ❌ | ❌ | ❌ | ⚠️ via Terraform | ✅ |
| KMS: decrypt vault data | ❌ | ❌ | ⛔ | ⚠️ only via S3 and SSM | ⚠️ only via SNS | ⛔ | ⛔ | ⚠️ if added to key policy |
| KMS: decrypt CloudTrail logs | ❌ | ❌ | ✅ (encryption context) | ❌ | ❌ | ❌ | ❌ | ❌ |
| Manage IAM roles and policies | ❌ | ❌ | ⚠️ `Bitwarden*` only | ❌ | ❌ | ❌ | ⚠️ `Bitwarden*` only | ✅ |
| Manage CloudTrail, Config, GuardDuty | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ | ✅ create / update | ❌ |
| Stop / delete CloudTrail, GuardDuty, Config | ❌ | ❌ | ✅ (alert fires) | ❌ | ❌ | ❌ | ⛔ | ⛔ |
| Revoke SG rules, restore S3 Block Public Access | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ✅ | ✅ |
| Terraform state read and lock | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ | ✅ |
| Leave the organization | – | – | – | – | – | – | ⛔ | – |

Every use of `BreakGlassRole`, every root activity and every change to security telemetry sends an email to the security SNS topic.

## KMS key policy (`alias/bitwarden-prod`)

| Statement | Principal | Actions | Restriction |
| --- | --- | --- | --- |
| Key Administrators | `BitwardenSecurityRole`, Terraform caller | Create, Describe, Enable, List, Put, Update, Revoke, Disable, Get, Delete, Tag, ScheduleKeyDeletion, Rotate | No Encrypt, Decrypt, ReEncrypt or GenerateDataKey |
| Admins write-only secrets | Same | `kms:Encrypt`, `kms:GenerateDataKey` | `kms:ViaService = ssm` |
| Admins read audit logs | Same | `kms:Decrypt` | Encryption context `aws:cloudtrail:arn` |
| Key Users | `BitwardenEc2Role`, `BitwardenRemediationRole` | Encrypt, Decrypt, ReEncrypt, GenerateDataKey, DescribeKey | `kms:ViaService` in S3, SSM, EC2, Secrets Manager, SNS |
| Grants | Key Users | CreateGrant, ListGrants, RevokeGrant | `kms:GrantIsForAWSResource = true` |
| Services | CloudTrail, CloudWatch Logs, EventBridge, CloudWatch alarms, Config | Service-specific | Encryption context or `aws:SourceAccount` |

There is no `arn:aws:iam::<account>:root` statement, so an identity policy with `kms:*` does not open the key to anyone. Rotation is yearly and automatic; the deletion window is 7 days (crypto-shredding, see the GDPR section of `enterprise-scaling-and-compliance.md`).

## Bitwarden application RBAC

The vault runs a **free Bitwarden organization**: at most 2 members and 2 collections, and no enterprise policies. The design below fits those limits and still demonstrates least privilege inside the vault.

| Account | Bitwarden role | Collections | Rights |
| --- | --- | --- | --- |
| Test user 1 | Owner | `Engineering`, `Shared-ReadOnly` | Manage members, collections and access |
| Test user 2 | User | `Engineering` (can edit), `Shared-ReadOnly` (view only) | Read and write in `Engineering`, view only in `Shared-ReadOnly`, nothing else |
| Test user 3 | Not an organization member | – | Personal vault only; demonstrates that a non-member cannot see shared items |

Controls and how they are enforced on the free plan:

| Control | Enforcement |
| --- | --- |
| Collection-level least privilege | Organization access settings above |
| Access revocation | Owner removes test user 2; the shared items disappear from that account (tested in the demo) |
| Two-step login (TOTP) for every account | Procedure: each test user enables TOTP and it is checked before the demo (NFR-8). The free plan cannot enforce it as a policy. |
| No real passwords | Only synthetic test credentials are stored |

Target state for a company rollout (Enterprise organization, see `enterprise-scaling-and-compliance.md`): Admin and custom roles, groups, SSO, and enforced policies for two-step login, master password strength (14+ characters) and disabled personal vault export.

## AWS Academy Learner Lab mode

Verified with a permission probe on 2026-12-09:

| Capability | Learner Lab | What we do |
| --- | --- | --- |
| `iam:CreateRole`, OIDC provider, permission boundaries, password policy | ❌ Denied | `enable_iam_management = false`. The IAM module is validated and scanned in CI only. |
| `iam:CreatePolicy` | ✅ | Not used, kept with the module. |
| Workload roles | Pre-created `LabRole`, `LabInstanceProfile` | `LabRole` acts as the EC2 role, the remediation Lambda role and the KMS Key User. |
| Human access | Single `voclabs` session role | `voclabs` is the KMS Key Administrator; it cannot decrypt vault data, which demonstrates separation of duties live. |
| KMS CMK, CloudTrail, GuardDuty, Config, EventBridge, Lambda, SNS | ✅ | Applied and working. |
| Organizations, SCPs | ❌ Denied | SCPs are provided as templates in `security/scp-templates/` and mirrored by IAM explicit denies. |

What `LabRole` can do is much broader than `BitwardenEc2Role`. This is a known platform limitation, recorded as risk R-09 in `threat-model-and-risk-register.md`.

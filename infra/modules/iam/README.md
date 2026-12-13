# IAM module

Owner: Security Engineer.

Everything here is behind `enable_iam_management`. In AWS Academy Learner Lab `iam:CreateRole` is denied, so the module is validated and scanned in CI but not applied; `LabRole` and `LabInstanceProfile` stand in for the workload roles. See `security/iam-rbac-matrix.md` for the full access matrix.

| Resource | Purpose |
| --- | --- |
| `BitwardenOps`, `BitwardenDevs`, `BitwardenSecurity` groups | Only right: assume the matching role with MFA, plus self-service MFA. No inline policies, nothing attached to users. |
| `BitwardenOpsRole` | Operate instances tagged `application=bitwarden`, backups, budgets, Session Manager. |
| `BitwardenDevRole` + `BitwardenDevBoundary` | Application logs (`/bitwarden/app`), metrics and a Session Manager shell. The boundary caps the role even if broader policies are attached later. |
| `BitwardenSecurityRole` | IAM, KMS key administration, CloudTrail, Config, GuardDuty. Writes new `/bitwarden/secrets/*` values write-only. Explicit deny on decrypting anything except CloudTrail logs and on reading secrets or backups. |
| `BitwardenEc2Role` + instance profile | SSM agent, write-only backups (no delete), read `/bitwarden/secrets/*`, KMS through S3/SSM only, logs `/bitwarden/*`. |
| `BitwardenRemediationRole` | Auto-remediation Lambda: revoke SG rules, restore S3 Block Public Access, publish alerts. |
| `BitwardenBackupRole` | AWS Backup service role for daily EBS snapshots (`AWSBackupServiceRolePolicyForBackup` only). Named `Bitwarden*` so the CI apply role can pass it. |
| GitHub OIDC provider, `BitwardenGitHubPlanRole`, `BitwardenGitHubApplyRole` | No static AWS keys in CI. Plan only from pull requests of this repository, apply only from `main`. Both are denied secrets, `kms:Decrypt` and backup downloads. |
| `BreakGlassRole` + `BitwardenBreakGlassBoundary` | Emergency access with MFA within 15 minutes, a boundary, explicit deny on disabling the audit trail, and an instant EventBridge alert on use. |
| `SSM-SessionManagerRunShell` | Run As via the `SSMSessionRunAs` role tag, session logging to `/bitwarden/ssm-sessions`. |
| `BitwardenSessionManagerGuardrails` | Denies `AWS-StartSSHSession` and port-forwarding documents, which bypass command logging. |
| Account password policy | CIS: 14 characters, complexity, 24 reuse prevention, 90-day rotation. |

IAM cannot set `MaxSessionDuration` below 1 hour, so the 30-minute break-glass session is enforced by the runbook (`--duration-seconds 1800`) and by the alert on every `AssumeRole`.

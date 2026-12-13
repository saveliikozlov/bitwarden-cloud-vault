# Threat model and risk register

Scope: self-hosted Bitwarden Lite (single container, SQLite) on one EC2 instance in a private subnet behind an Application Load Balancer, with S3 backups, in a single AWS account (AWS Academy Learner Lab). Method: STRIDE over the main assets, scored as Likelihood x Impact (1-5 each).

## Assets

| Asset | Why it matters |
| --- | --- |
| Encrypted vault database (SQLite in `/opt/bitwarden/bwdata` on the encrypted EBS volume) | Every corporate credential. Vault items are encrypted client-side, but metadata and the encrypted blobs are still valuable to an attacker. |
| Backups in S3 | Full copy of the vault, outside the instance. |
| Application secrets (`/bitwarden/secrets/*`: installation id and key, SMTP credentials) | Allow impersonating the server towards Bitwarden and sending mail as the vault. |
| KMS key `alias/bitwarden-prod` | Decrypts backups and secrets. Deleting it destroys them (crypto-shredding). |
| AWS control plane (IAM, CloudTrail, Terraform state) | Whoever controls it controls everything above. |

## Threats

| # | STRIDE | Threat | Entry point |
| --- | --- | --- | --- |
| T1 | Spoofing | Stolen AWS credentials of a team member are used to log in | Phishing, leaked laptop |
| T2 | Elevation | A developer or CI pipeline grants itself more rights | IAM write access, malicious pull request |
| T3 | Information disclosure | Backups become public or are downloaded by an insider | S3 bucket policy, ACL, over-broad IAM |
| T4 | Information disclosure | Secrets leak through Git, Terraform state or logs | Code, `.tfvars`, state file |
| T5 | Tampering | Admin ports (SSH/RDP) opened to the internet and brute forced | Security Group change |
| T6 | Repudiation | Attacker disables CloudTrail or GuardDuty to hide activity | Telemetry APIs |
| T7 | Tampering / DoS | Ransomware deletes backups and the vault | Delete APIs, compromised host |
| T8 | Information disclosure | Instance compromised through an unpatched Bitwarden or OS vulnerability | Public HTTPS endpoint |
| T9 | Elevation | Root user or an emergency role is misused | Console sign-in |
| T10 | DoS (financial) | Resource abuse exhausts the 50 USD budget and the lab account is frozen | Crypto-mining, runaway resources |

## Risk register

| ID | Threat | L | I | Inherent | Controls in place | Residual |
| --- | --- | --- | --- | --- | --- | --- |
| R-01 | T1 stolen credentials | 4 | 5 | 20 High | MFA required to assume every human role; no permissions on IAM users; 1 h sessions; CIS password policy; GuardDuty for anomalous API use | 6 Low |
| R-02 | T2 privilege escalation | 3 | 5 | 15 High | `BitwardenDevBoundary`; IAM writes limited to `Bitwarden*`; plan role read-only and limited to pull requests; apply only from `main` with review | 6 Low |
| R-03 | T3 public or stolen backups | 3 | 5 | 15 High | S3 Block Public Access; bucket policy denies non-TLS and deletion; auto-remediation restores Block Public Access within seconds; Security, CI and Dev explicitly denied `GetObject` on backups; KMS encryption | 4 Low |
| R-04 | T4 secret leakage | 3 | 4 | 12 Medium | Secrets only in SSM `SecureString`, never written by Terraform (not in state); `.tfvars` gitignored; gitleaks in CI; Security role cannot read secrets | 4 Low |
| R-05 | T5 open admin ports | 4 | 4 | 16 High | No SSH: Session Manager only, with Run As and session logging; SSH and port-forwarding documents explicitly denied; auto-remediation revokes `0.0.0.0/0` on 22/3389 (measured 4 s); Config rule `restricted-common-ports` | 3 Low |
| R-06 | T6 blinding the audit trail | 2 | 5 | 10 Medium | Multi-region CloudTrail with log file validation; log bucket denies deletion; alert on `StopLogging`, `DeleteTrail`, `DeleteDetector`, `StopConfigurationRecorder`; CI and BreakGlass explicitly denied these actions | 4 Low |
| R-07 | T7 ransomware / backup deletion | 2 | 5 | 10 Medium | Bucket policy denies `DeleteObject`, `DeleteBucket`; versioning; EC2 role is write-only; restore test documented. No Object Lock (temporary student account) | 5 Medium |
| R-08 | T8 host compromise | 3 | 5 | 15 High | Private subnet, ALB with TLS only, IMDSv2, SSM patching, GuardDuty EC2 findings with alert at severity 7+, isolation runbook; client-side vault encryption limits the impact | 6 Low |
| R-09 | Learner Lab `LabRole` is broader than least privilege | 5 | 3 | 15 High | Accepted platform limitation; the least-privilege roles exist in code and pass CI scans; `LabRole` is still blocked from Organizations and IAM role creation | 9 Medium (accepted) |
| R-10 | T9 root or BreakGlass misuse | 1 | 5 | 5 Low | Instant alert on any root activity and every `BreakGlassRole` assumption; BreakGlass needs MFA within 15 min and cannot disable telemetry | 2 Low |
| R-11 | T10 budget exhaustion | 3 | 4 | 12 Medium | Budget alerts at 50 % and 90 %; GuardDuty paid plans explicitly disabled; scoped Config; free-tier CloudTrail; incident runbook scenario 1 | 4 Low |

Scoring: 1-6 Low, 7-12 Medium, 13-25 High. Residual risk is re-scored assuming the listed controls work.

## Accepted residual risks

1. **R-07, no immutable backups.** Object Lock in Compliance mode would make the bucket impossible to delete at the end of the course. In production we would enable Object Lock and AWS Backup Vault Lock.
2. **R-09, broad `LabRole`.** Cannot be changed inside Learner Lab. In a standard account `enable_iam_management = true` replaces it with the dedicated roles.
3. **Single instance.** No high availability, accepted for the MVP and budget. Recovery relies on backups and the restore runbook.

# Secrets management

Owner: Security Engineer. Covers how Bitwarden application secrets are stored, who can write and read them, and how to rotate them.

## Where secrets live

All runtime secrets are SSM Parameter Store `SecureString` parameters under `/bitwarden/secrets/`, Standard tier (free). They are encrypted with the shared CMK `alias/bitwarden-prod`, or with the AWS-managed `alias/aws/ssm` when `enable_kms_cmk = false`.

| Parameter | Used as | Consumer |
| --- | --- | --- |
| `/bitwarden/secrets/installation-id` | `BW_INSTALLATION_ID` | `app/scripts/load-secrets.sh` |
| `/bitwarden/secrets/installation-key` | `BW_INSTALLATION_KEY` | `app/scripts/load-secrets.sh` |
| `/bitwarden/secrets/smtp-email` | `globalSettings__mail__replyToEmail` | `app/scripts/load-secrets.sh` |
| `/bitwarden/secrets/smtp-host` | `globalSettings__mail__smtp__host` | `app/scripts/load-secrets.sh` |
| `/bitwarden/secrets/smtp-username` | `globalSettings__mail__smtp__username` | `app/scripts/load-secrets.sh` |
| `/bitwarden/secrets/smtp-password` | `globalSettings__mail__smtp__password` | `app/scripts/load-secrets.sh` |

`load-secrets.sh` runs as root on the Bitwarden host and writes the values into `/opt/bitwarden/.env` with mode `0600`.

## Who can do what

| Principal | Write a value | Read a value | Enforced by |
| --- | --- | --- | --- |
| `BitwardenSecurityRole` | ✅ write-only | ⛔ | IAM allow on `ssm:PutParameter` for the prefix; IAM deny on reads; KMS key policy gives admins `Encrypt` via SSM but no `Decrypt` |
| `BitwardenEc2Role` (LabRole in Learner Lab) | ❌ | ✅ | IAM allow on the prefix; KMS Key User via `kms:ViaService = ssm` |
| `BitwardenOpsRole`, `BitwardenDevRole` | ❌ | ❌ | No grant |
| GitHub plan and apply roles | ❌ | ⛔ | `BitwardenCiDataGuardrails`: deny reads on the prefix, deny `GetParametersByPath` and `kms:Decrypt` on `*` |
| `BreakGlassRole` | ✅ | ✅ | Emergency only, alert on every use |

`ssm:GetParametersByPath` is denied on `*` for the Security and CI roles because it is authorized against the requested path only: a recursive read of `/bitwarden` would otherwise bypass a deny scoped to `/bitwarden/secrets/*`.

## Why Terraform does not manage the values

- Terraform stores every attribute it manages in state, so a value set through `aws_ssm_parameter` would sit in the state bucket in plain text.
- Terraform refreshes `SecureString` parameters with decryption on every plan. The CI roles are explicitly denied that, by design.

Terraform therefore owns the key, the IAM and KMS policies and the optional Secrets Manager container. The values are written out of band with `security/scripts/seed-secrets.sh`.

## Seeding and rotation

Run from AWS CloudShell, Linux or macOS while signed in as `BitwardenSecurityRole` (in Learner Lab, the `voclabs` session):

```bash
# All six parameters, with the key Terraform reports for the current mode
security/scripts/seed-secrets.sh "$(terraform -chdir=infra output -raw security_ssm_kms_key_id)"

# Rotate one value
security/scripts/seed-secrets.sh alias/bitwarden-prod smtp-password
```

The script reads each value without echo, rejects values that `load-secrets.sh` cannot write safely (quotes, backslashes, line breaks) and passes them to the AWS CLI through a `0600` temp file, never as a command-line argument.

After a rotation, Ops reruns `load-secrets.sh` on the host and restarts the container with `sudo bitwarden-ops restart`. Parameter Store keeps the previous versions, so a bad value can be rolled back.

## Secrets Manager demo (optional)

`enable_secrets_manager_demo = true` creates `bitwarden-prod/demo/smtp-password` in Secrets Manager (0.40 USD per month) to demonstrate a resource policy (lecture 5):

- `secretsmanager:GetSecretValue` is denied to every principal except the workload role (`aws:PrincipalArn`).
- All requests without TLS are denied.
- Deletion without the 7-day recovery window is denied.
- `block_public_policy = true` rejects any policy that would make the secret public.

Terraform creates no secret version, so no value reaches state.

## Crypto-shredding

Scheduling deletion of the CMK (7-day window) makes every `SecureString` value, the encrypted backups and the encrypted logs permanently unreadable. This is the GDPR erasure path described in `security/enterprise-scaling-and-compliance.md`.

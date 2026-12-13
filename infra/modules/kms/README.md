# KMS and secrets module

Owner: Security Engineer.

Creates one shared Customer Managed Key (`alias/bitwarden-prod`) behind `enable_kms_cmk`, and turns on account-level EBS encryption by default.

## Separation of duties

| Principal | Can do | Cannot do |
| --- | --- | --- |
| Key Administrators (`BitwardenSecurityRole`, or `voclabs` in Learner Lab) | Manage key policy, rotation, tags, deletion; store new SSM SecureString values; read CloudTrail log files | Decrypt backups, secrets or any other application data |
| Key Users (`BitwardenEc2Role`, or `LabRole` in Learner Lab) | Encrypt and decrypt only through S3, SSM, EC2, Secrets Manager and SNS (`kms:ViaService`) | Use the key directly, change the key policy |
| AWS services (CloudTrail, CloudWatch Logs, EventBridge, CloudWatch alarms) | Encrypt their own data, scoped by encryption context or source account | Anything outside their own resources |

The key policy has no `arn:aws:iam::<account>:root` statement, so an IAM identity policy with `kms:*` does not grant access to the key.

## Secrets

Terraform never writes secret values, so they never end up in Terraform state or in CI. Values are stored under `/bitwarden/secrets/` with `security/scripts/seed-secrets.sh`, which reads them without echo and never passes them as command-line arguments. See `security/secrets-management.md`.

`enable_secrets_manager_demo = true` adds one Secrets Manager secret (no value) with a resource policy: reads only by the workload role, TLS only, no deletion without the recovery window, and public policies blocked.

## Learner Lab

With `enable_kms_cmk = false`, S3, SSM and EBS fall back to AWS-managed keys. The CMK costs about 1 USD per month.

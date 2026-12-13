# Backup and patching module

Owner: Ops and Support.

This module provides automated backups targeting RPO 24 hours and RTO 1 hour alongside host OS patching for Amazon Linux 2023 within the 50 USD course budget:

- Encrypted versioned S3 backup bucket named `<name_prefix>-backups-<account_id>` with Block Public Access, `BucketOwnerEnforced`, SSE-KMS using the shared CMK when `enable_kms_cmk = true` or SSE-S3 AES256 fallback, lifecycle expiration of 30 days for current objects plus 30 days for noncurrent versions for up to 60 days total retention without Glacier transitions, a bucket policy denying HTTP, encryption downgrades, and object or bucket deletion, and the Learner Lab CloudFormation bare bucket option.
- AWS Backup vault and daily EBS snapshot plan running at 03:00 UTC with 14-day retention and no cold storage transitions, scoped through a resource-tag `condition` ANDed with `volume/*` so only EBS volumes tagged `Backup = "true"` are snapped without duplicating EC2 jobs or snapping the NAT volume.
- Daily SSM State Manager association at 02:00 UTC running the Terraform-managed `bitwarden-prod-bitwarden-s3-backup` Command document with no user-supplied shell parameters. The script uses preinstalled Python 3 `sqlite3` online backup with `PRAGMA integrity_check` to archive `/opt/bitwarden/bwdata` including data-protection keys, excludes live WAL and SHM files from raw copy, prunes stale files before starting, verifies a `.sha256` sidecar, and uploads over HTTPS through the S3 Gateway Endpoint. This backup script targets Bitwarden Lite with SQLite. If PostgreSQL is adopted later, add `pg_dump`.
- EventBridge failure alerts named `<name_prefix>-*` routing failed AWS Backup jobs, failed SSM backup associations, failed or timed-out SSM commands, and failed Maintenance Window runs to the existing security alerts SNS topic.
- Single OS patching workflow using one custom `AMAZON_LINUX_2023` Patch Baseline registered as the regional default approving Critical and Important security updates after a 3-day bake window and one weekly SSM Maintenance Window on Sundays at 04:00 UTC, avoiding duplication with Systems Manager Quick Setup.

## Learner Lab prerequisites

Before enabling AWS Backup in Learner Lab, verify that `LabRole` trusts `backup.amazonaws.com`:

```bash
aws iam get-role --role-name LabRole --query Role.AssumeRolePolicyDocument
```

If `backup.amazonaws.com` is absent or AWS Backup APIs are denied, set `enable_aws_backup = false` in local `terraform.tfvars`. Disabling AWS Backup removes automated EBS snapshots while keeping daily encrypted S3 vault archives active. In a standard AWS account with `enable_iam_management = true`, root wiring passes `BitwardenBackupRole` automatically via `module.iam.backup_role_arn`.

## Teardown order in Learner Lab mode

The S3 bucket policy denies `s3:DeleteObject`, `s3:DeleteObjectVersion`, and `s3:DeleteBucket`, and CloudFormation cannot delete a non-empty versioned bucket:

1. Remove the bucket policy first with `terraform destroy -target=module.backup.aws_s3_bucket_policy.backups`.
2. Delete all object versions and delete markers from the backup bucket using boto3 `boto3.resource("s3").Bucket(name).object_versions.delete()`.
3. Run `terraform destroy`.

## Key inputs

| Name | Default | Purpose |
| --- | --- | --- |
| `name_prefix` | required | Prefix for backup and patching resource names |
| `project_name` | `bitwarden` | Application tag value targeted by SSM backup and patching |
| `kms_key_arn` | `null` | Shared CMK ARN for S3 backup encryption; null uses AES256 |
| `create_bucket_with_cloudformation` | `false` | Use the Learner Lab CloudFormation bare bucket workaround |
| `enable_aws_backup` | `true` | Provision AWS Backup vault, plan, and volume selection |
| `backup_role_arn` | `null` | IAM role ARN for AWS Backup; null defaults to `AWSBackupDefaultServiceRole` |
| `enable_failure_alerts` | `false` | Enable EventBridge alerts for backup and patching failures |
| `alert_topic_arn` | `null` | SNS topic ARN for failure alerts when `enable_failure_alerts = true` |
| `backup_retention_days` | `30` | S3 retention in days for current Bitwarden vault archives |
| `ebs_snapshot_retention_days` | `14` | Retention in days for daily EBS snapshots |
| `patch_approve_after_days` | `3` | Bake window in days for Critical and Important AL2023 security patches |
| `maintenance_window_role_arn` | `null` | Optional IAM role ARN for Maintenance Window tasks; null uses SSM SLR |

## Key outputs

- `backup_bucket_name`, `backup_bucket_arn`
- `backup_vault_name`, `backup_vault_arn`, `backup_plan_id`
- `vault_backup_ssm_document_name`
- `patch_baseline_id`, `maintenance_window_id`

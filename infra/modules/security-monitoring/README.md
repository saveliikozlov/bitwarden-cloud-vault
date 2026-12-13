# Security monitoring and remediation module

Owner: Security Engineer.

| Component | Details |
| --- | --- |
| CloudTrail | One multi-region trail, management events only (free first copy), log file validation, CMK encryption when enabled. |
| Log bucket | Block Public Access, BucketOwnerEnforced, versioning, deny non-TLS, deny object and bucket deletion, 90-day expiry. No Object Lock so the student account can be cleaned up. |
| SNS `security-alerts` | Email subscription, CMK-encrypted (the AWS-managed `aws/sns` key cannot be used by EventBridge). |
| EventBridge alerts | Root activity, `BreakGlassRole` assumed, GuardDuty severity >= 7, attempts to stop or change CloudTrail, GuardDuty, Config or Flow Logs. |
| Auto-remediation | EventBridge -> Lambda on `AuthorizeSecurityGroupIngress` and S3 public access changes. Revokes SSH/RDP open to `0.0.0.0/0` or `::/0`, re-enables S3 Block Public Access, emails the details. A CloudWatch alarm fires if the Lambda itself fails. |
| GuardDuty | Behind `enable_guardduty`. Core detector, 15-minute finding export, paid protection plans explicitly disabled. |
| AWS Config | Behind `enable_aws_config`. Scoped recorder (6 resource types) and rules `encrypted-volumes`, `s3-bucket-public-read-prohibited`, `restricted-common-ports`, `cloud-trail-enabled`, `iam-password-policy`, `required-tags`. |

## Learner Lab notes

- An AWS Academy SCP denies `s3:GetBucketObjectLockConfiguration`, which `aws_s3_bucket` reads on every refresh. With `create_bucket_with_cloudformation = true` the bare bucket comes from a one-resource CloudFormation stack; all its settings stay in Terraform.
- `LabRole` does not trust `config.amazonaws.com`, so Config uses the `AWSServiceRoleForConfig` service-linked role.
- The remediation Lambda runs as `LabRole`; in a standard account it uses `BitwardenRemediationRole` from the IAM module.

## Testing the remediation

```bash
SG=$(aws ec2 create-security-group --group-name remediation-test-sg --description test --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port 22 --cidr 0.0.0.0/0
# Within seconds the rule is revoked and an email arrives.
aws ec2 describe-security-groups --group-ids "$SG" --query 'SecurityGroups[0].IpPermissions'
```

Verified in Learner Lab on 2026-12-09: the rule was revoked 4 seconds after it was added.

## Teardown

The log bucket policy denies `DeleteObject`, `DeleteObjectVersion` and `DeleteBucket` for everyone, and CloudFormation cannot delete a bucket that still has objects. In Learner Lab mode a plain `terraform destroy` therefore stops at `aws_cloudformation_stack.log_bucket`. The same applies to the backup and ALB log buckets.

1. Run `terraform destroy`. Terraform removes the bucket policies first, then fails on the non-empty CloudFormation buckets.
2. Empty every remaining bucket, including old versions and delete markers (AWS CloudShell has `boto3`):

   ```bash
   for b in bitwarden-prod-security-logs-<account-id> bitwarden-prod-backups-<account-id> bitwarden-prod-alb-logs-<account-id>; do
     python3 -c "import boto3, sys; boto3.resource('s3').Bucket(sys.argv[1]).object_versions.delete()" "$b"
   done
   ```

3. Run `terraform destroy` again.

In a standard account the buckets are plain `aws_s3_bucket` resources with `force_destroy = true`, so step 1 already succeeds once the bucket policy is gone.

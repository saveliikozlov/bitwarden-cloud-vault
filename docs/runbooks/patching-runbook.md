# OS patching and backup recovery runbook

Owner: Ops and Support.

This runbook covers host OS security patching on Amazon Linux 2023, scheduled Bitwarden Lite vault backups, post-patch verification, and disaster recovery within the project targets of RPO 24 hours and RTO 1 hour.

## Scope and separation of responsibilities

- Host OS patching on the Bitwarden EC2 instance runs through one AWS Systems Manager Maintenance Window and one custom Patch Baseline in `infra/modules/backup/patching.tf`. Do not enable AWS Systems Manager Quick Setup Patch Policy, because overlapping schedules cause unplanned reboots and compliance drift.
- The stateless `fck-nat` NAT instance is not patched in place. Refresh it by launching a newer official `fck-nat` AMI through Terraform replacement.
- Container image updates for Bitwarden Lite, `ghcr.io/bitwarden/lite`, sit outside SSM Patch Manager scope and follow the application developer guide in `docs/runbooks/container-update-guide.md`, added in the app documentation pull request.

## Automated schedule in UTC

| Time in UTC | Mechanism | Purpose |
| --- | --- | --- |
| Daily 02:00 | SSM State Manager `bitwarden-prod-daily-bitwarden-s3-backup` | Run Python 3 SQLite online backup with `PRAGMA integrity_check` over `/opt/bitwarden/bwdata`, include data-protection keys, verify a `.sha256` sidecar, and upload to S3 via the S3 Gateway Endpoint |
| Daily 03:00 | AWS Backup `bitwarden-prod-daily-ebs-plan` | Incremental encrypted snapshot of EBS volumes matching `Backup = "true"` with 14-day retention and no cold storage transitions |
| Sundays 04:00 | SSM Maintenance Window `bitwarden-prod-os-patching` | Install approved Critical and Important Amazon Linux 2023 security updates via `AWS-RunPatchBaseline` with `RebootIfNeeded` |

Running the S3 archive at 02:00 UTC and the EBS snapshot at 03:00 UTC ensures two fresh recovery points exist before any Sunday 04:00 UTC patch reboot. Any failed AWS Backup job, failed SSM State Manager backup association, failed or timed-out SSM command, or failed Maintenance Window run sends an alert to the security alerts SNS topic via EventBridge.

### AWS Academy Learner Lab session schedule

In AWS Academy Learner Lab, EC2 instances stop automatically when a 4-hour lab session ends, so overnight UTC schedules are normally missed. SSM State Manager runs missed associations automatically once the instance comes back online, whereas SSM Maintenance Windows do not retroactively execute missed windows. Before ending an active lab session after vault changes, trigger an on-demand S3 backup and run a manual patch scan or install when scheduled windows were skipped.

## Patch baseline and Amazon Linux 2023 release locking

- The custom baseline `bitwarden-prod-al2023-security-baseline` targets operating system `AMAZON_LINUX_2023` and is registered as the regional default baseline.
- Auto-approval rules cover `Security` updates with severity `Critical` or `Important` after a 3-day bake period.
- Non-security bug fixes and enhancement updates stay outside automatic installation to limit unexpected churn on the single vault host.
- Amazon Linux 2023 locks `dnf` repositories to a specific AMI release version, and SSM Patch Manager evaluates updates against that pinned releasever. Verify on the live host whether new advisories require advancing the releasever with `echo latest > /etc/dnf/vars/releasever` or setting an explicit target release before a maintenance window.
- Package downloads on Amazon Linux 2023 traverse the S3 Gateway VPC Endpoint over HTTPS without opening outbound port 80.

## Weekly verification after patching

Run these commands from an authenticated Ops session in `us-east-1` after the Sunday window or manual patch run completes:

1. Check SSM Patch Manager compliance status:
   ```bash
   aws ssm list-compliance-summaries --filters Key=ComplianceType,Values=Patch
   aws ssm describe-instance-patch-states --instance-ids <instance-id>
   ```
2. Inspect the most recent `AWS-RunPatchBaseline` command executions and fetch detailed stdout or stderr:
   ```bash
   aws ssm list-commands --filters key=DocumentName,value=AWS-RunPatchBaseline --max-items 5
   aws ssm get-command-invocation --command-id <command-id> --instance-id <instance-id>
   ```
3. Confirm the Bitwarden Lite container restarted cleanly after any OS reboot:
   ```bash
   aws ssm start-session --target <instance-id>
   sudo /usr/local/sbin/bitwarden-ops status
   ```
4. Confirm the ALB target group reports the instance healthy on `/alive` and verify HTTPS login at the custom domain:
   ```bash
   aws elbv2 describe-target-health --target-group-arn <target-group-arn>
   ```

## Emergency out-of-band security patching

Because the default patch baseline holds new advisories for 3 days, running plain `AWS-RunPatchBaseline` will not install a brand-new zero-day fix until the bake window expires. Use one of these bypass procedures instead:

1. Trigger an on-demand S3 vault backup first and verify the new `.tar.gz` and `.sha256` files appear in `s3://bitwarden-prod-backups-<account-id>/bitwarden-vault/`:
   ```bash
   aws ssm send-command \
     --document-name bitwarden-prod-bitwarden-s3-backup \
     --targets Key=tag:application,Values=bitwarden Key=tag:Role,Values=bitwarden
   ```
2. Install the specific advisory immediately as root via SSM Run Command, bypassing the 3-day baseline delay:
   ```bash
   aws ssm send-command \
     --document-name AWS-RunShellScript \
     --targets Key=tag:application,Values=bitwarden Key=tag:Role,Values=bitwarden \
     --parameters 'commands=["dnf upgrade --advisory=<ALAS2023-ID> --releasever=latest -y"]'
   ```
   Alternatively, upload a YAML override list and pass `InstallOverrideList` to `AWS-RunPatchBaseline`.
3. Reboot the host if kernel or glibc updates require it, then run the weekly verification checks above.

## Rollback and disaster recovery

If an OS patch or host failure prevents Bitwarden Lite from starting, recover within the 1-hour RTO target using one of two paths. In AWS Academy Learner Lab, `LabRole` permits S3 restore operations. In a standard AWS account with the shared KMS CMK enabled, `BitwardenEc2Role` cannot read S3 backups and `BitwardenOpsRole` cannot decrypt with the CMK, so S3 restores require either a dedicated restore role agreed with the Security Engineer or the approved `BreakGlassRole` procedure including temporary KMS Key Policy approval.

### Restore from the S3 vault archive on a fresh host

1. Take an emergency EBS snapshot of the broken host's root volume before replacing the instance, because the root volume has `delete_on_termination = true`:
   ```bash
   aws ec2 create-snapshot --volume-id <root-volume-id> --description "Pre-replace forensic snapshot"
   ```
2. Replace the broken EC2 instance through Terraform and wait until `/var/lib/bitwarden-bootstrap-complete` exists on the fresh Amazon Linux 2023 host.
3. Redeploy `/opt/bitwarden/docker-compose.yml` and reload runtime secrets from AWS SSM Parameter Store `/bitwarden/secrets/*` as root via SSM Run Command, because compose files and secrets are intentionally excluded from the vault archive.
4. Download the latest `.tar.gz` archive and its `.sha256` sidecar from `s3://bitwarden-prod-backups-<account-id>/bitwarden-vault/` as root and verify integrity with `sha256sum -c`.
5. Stop Bitwarden Lite, move any existing `/opt/bitwarden/bwdata` aside so stale SQLite `-wal` or `-shm` files cannot corrupt the restored database, create a fresh `/opt/bitwarden/bwdata`, extract the verified archive, restore ownership `chown -R 911:911 /opt/bitwarden/bwdata` and mode `chmod 0700 /opt/bitwarden/bwdata`, and start Bitwarden Lite.
6. Confirm ALB target health on `/alive`, MFA login, collections, and synthetic vault entries.

### Restore the root EBS volume from AWS Backup

1. Open AWS Backup vault `bitwarden-prod-backup-vault` and pick the latest completed recovery point created prior to the faulty patch run.
2. Start a restore job for the EBS volume in `us-east-1a` with encryption enabled.
3. Tag the restored EBS volume with `Backup = "true"` and the four mandatory tags `application`, `owner`, `environment`, and `costcenter` so AWS Config `required-tags` and AWS Backup selection remain compliant.
4. Stop the Bitwarden EC2 instance, detach the broken root volume, attach the restored volume as `/dev/xvda`, and start the instance.
5. Reconcile Terraform state with `terraform plan` and confirm Bitwarden Lite health behind the ALB.

## Documented restore test checklist

Execute and screenshot this verification with the App Developer before the final presentation:

1. Create a synthetic test login item inside a Bitwarden collection.
2. Trigger `bitwarden-prod-bitwarden-s3-backup` via SSM and verify both `.tar.gz` and `.sha256` objects in S3.
3. Perform a clean restore into a test host or moved-aside `/opt/bitwarden/bwdata` directory using the S3 archive restore procedure above.
4. Confirm the synthetic item, organization, users, collections, and MFA all work after restore, and record elapsed recovery time against the 1-hour RTO target.

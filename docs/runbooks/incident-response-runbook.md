# Incident response runbook

Owners: Security Engineer (security alerts), Ops and Support (budget, availability).
Alerts arrive by email from the SNS topic `bitwarden-prod-security-alerts` with the subject prefix `[Bitwarden SECURITY]`, and from AWS Budgets.

All commands assume `us-east-1` and a session in the right role (`BitwardenSecurityRole` or `BitwardenOpsRole`; `voclabs` in Learner Lab).

## Severity and first response

| Severity | Examples | Respond within |
| --- | --- | --- |
| Critical | Root activity, telemetry disabled, GuardDuty severity >= 8, remediation failed | 15 minutes |
| High | BreakGlassRole used, GuardDuty 7-7.9, budget 90 % | 1 hour |
| Medium | Auto-remediated SG or S3 change, budget 50 % | Same day |

Every incident follows NIST SP 800-61: **Detect → Analyze → Contain → Eradicate → Recover → Lessons learned.** Write the timeline in the team chat as you go.

---

## Scenario 1: budget reached 90 %

**Detect.** AWS Budgets email "90 % of 50 USD", or the Learner Lab budget counter.

**Analyze (10 min).**
1. Find what is spending:
   ```bash
   aws ce get-cost-and-usage --time-period Start=$(date -d '-7 days' +%F),End=$(date +%F) \
     --granularity DAILY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE
   ```
2. Typical causes: an instance type bigger than `t3.small`, a forgotten NAT Gateway or second instance, CloudWatch Logs without retention, GuardDuty paid plans switched on, Config recording all resources.
3. Check for abuse (crypto-mining) as well: GuardDuty findings of type `CryptoCurrency:*`, unknown instances in other regions:
   ```bash
   for r in us-east-1 us-west-2; do aws ec2 describe-instances --region $r \
     --query 'Reservations[].Instances[].[InstanceId,InstanceType,State.Name,Tags]'; done
   ```

**Contain.**
1. Unknown resources: stop them immediately, then treat it as Scenario 2 (compromise).
2. Known but oversized: stop the non-essential resources (test instances, NAT). Bitwarden itself can be stopped overnight:
   ```bash
   aws ec2 stop-instances --instance-ids <bitwarden-instance-id>
   ```

**Recover.** Fix the root cause in Terraform (instance type, retention, feature flag), open a PR, apply. Confirm the forecast in Cost Explorer is under 50 USD.

**Lessons learned.** Add the missing guardrail (validation in `variables.tf`, Config rule, or budget action).

---

## Scenario 2: security alert on an open Security Group or suspicious EC2 activity

**Detect.** One of:
- `[Bitwarden SECURITY] Auto-remediated open admin port on sg-...`
- `[Bitwarden SECURITY] REMEDIATION FAILED ...` (Critical)
- `[Bitwarden SECURITY] HIGH GuardDuty finding (severity 7+) ...` for an EC2 instance, for example `Backdoor:EC2/C&CActivity`, `UnauthorizedAccess:EC2/SSHBruteForce`, `CryptoCurrency:EC2/BitcoinTool`

**Analyze (15 min).**
1. Who made the change and from where. The email has the actor ARN and source IP; confirm in CloudTrail:
   ```bash
   aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AuthorizeSecurityGroupIngress \
     --max-results 10 --query 'Events[].[EventTime,Username,CloudTrailEvent]'
   ```
2. Was it a planned change by a team member? Ask in the team chat. If yes and remediation worked: close as Medium, remind the person to use Terraform and Session Manager instead of SSH.
3. If the actor is unknown, the IP is unexpected, or it is a GuardDuty finding: treat as a compromise and continue.
4. For GuardDuty, read the finding:
   ```bash
   DET=$(aws guardduty list-detectors --query 'DetectorIds[0]' --output text)
   aws guardduty list-findings --detector-id $DET --finding-criteria '{"Criterion":{"severity":{"Gte":7}}}'
   aws guardduty get-findings --detector-id $DET --finding-ids <id>
   ```

**Contain: isolate the EC2 instance (lecture 8).** Do not terminate it, we need it for forensics.
1. Snapshot the volumes first (evidence):
   ```bash
   aws ec2 describe-instances --instance-ids $ID --query 'Reservations[].Instances[].BlockDeviceMappings[].Ebs.VolumeId' --output text \
     | xargs -n1 -I{} aws ec2 create-snapshot --volume-id {} --description "IR evidence $ID $(date +%F)" \
       --tag-specifications 'ResourceType=snapshot,Tags=[{Key=incident,Value=true}]'
   ```
2. Isolate with the AWS-managed SSM Automation runbook, which swaps the instance's Security Groups for a quarantine group with no inbound or outbound rules:
   ```bash
   aws ssm start-automation-execution --document-name AWSSupport-ContainEC2Instance \
     --parameters "InstanceId=$ID,Action=Contain,AutomationAssumeRole=<role with ec2 and ssm permissions>"
   ```
   Manual equivalent if the runbook is unavailable:
   ```bash
   VPC=$(aws ec2 describe-instances --instance-ids $ID --query 'Reservations[0].Instances[0].VpcId' --output text)
   QSG=$(aws ec2 create-security-group --group-name quarantine-$ID --description "IR quarantine" --vpc-id $VPC --query GroupId --output text)
   aws ec2 revoke-security-group-egress --group-id $QSG --protocol -1 --cidr 0.0.0.0/0
   aws ec2 modify-instance-attribute --instance-id $ID --groups $QSG
   ```
3. Detach the instance from the ALB target group so users get a maintenance error instead of a compromised server.
4. Revoke the instance role's active sessions: in IAM, on the instance role, "Revoke active sessions" (adds a deny for tokens issued before now). In Learner Lab, note that `LabRole` cannot be modified; stopping the instance is the fallback.
5. If a human credential was used: disable the IAM user's access keys and console password, force MFA reset.

**Eradicate.**
1. Find the root cause from CloudTrail, GuardDuty and the SSM session logs in `/bitwarden/ssm-sessions`.
2. Rebuild, do not clean: launch a fresh instance from Terraform and restore the latest backup taken before the first malicious event.
3. Rotate everything the host could read: `/bitwarden/secrets/*` (installation key and SMTP credentials, with `security/scripts/seed-secrets.sh`) and the ACM/TLS material if the private key was on disk.

**Recover.**
1. Restore from S3 backup (see the backup and restore runbook), verify login, MFA and collection access with the test users.
2. Attach the new instance to the ALB, watch GuardDuty and CloudWatch for 24 hours.
3. Because Bitwarden encrypts vault items client-side with the users' master passwords, a server compromise does not reveal item contents directly. Still ask users to rotate the master password and the most critical stored credentials if the database was exfiltrated.

**Lessons learned.** Within 5 working days: timeline, root cause, which control failed or was missing, Terraform or policy change to prevent it.

---

## Other alerts, quick reference

| Alert | First action |
| --- | --- |
| Root activity | Confirm with the account owner within 15 min. If not them: change the root password, rotate root MFA, look for new IAM users, roles and access keys created in the last 24 h. |
| BreakGlassRole assumed | Confirm an approved emergency exists. The session must be started with `--duration-seconds 1800` and closed after use. If not approved: Scenario 2, step "human credential". |
| Security telemetry changed | Check whether a Terraform apply was running at that time. If not: re-enable immediately (`aws cloudtrail start-logging --name bitwarden-prod-trail`), then investigate the actor as a compromise. |
| Remediation failed | Open the Lambda logs `/aws/lambda/bitwarden-prod-security-autoremediation`, fix the exposure manually, then fix the function. |

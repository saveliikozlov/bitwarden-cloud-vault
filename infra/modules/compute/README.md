# Compute module

Owner: Ops and Support.

This module provisions the Bitwarden Lite EC2 host and public Application Load Balancer with ACM HTTPS termination:

- Single `t3.small` Amazon Linux 2023 EC2 instance inside `private-app-az1` with `cpu_credits = "standard"`, IMDSv2 enforced at hop limit 1, encrypted 20 GiB `gp3` root EBS volume, and `Backup = "true"` plus mandatory cost-allocation tags propagated to both the instance and EBS volume.
- Non-secret bootstrap script that provisions unprivileged `bwreadonly`, `bwdev`, and `bwops` users before any network calls, restricts `bwops` container lifecycle actions to a root-owned `/usr/local/sbin/bitwarden-ops` sudo wrapper instead of the root-equivalent `docker` group, blocks EC2 IMDS access for non-root local users via a persistent `iptables` systemd unit, creates `/opt/bitwarden/bwdata`, `/opt/bitwarden/logs`, and `/opt/bitwarden/backups` owned by container UID and GID `911:911` with mode `0700`, updates Amazon Linux 2023 via `--releasever=latest`, installs Docker, `rsyslog` writing `/var/log/secure`, and SHA-256 verified Docker Compose `v2.40.3`, configures bounded Docker JSON log rotation, and writes `/var/lib/bitwarden-bootstrap-complete`.
- Internet-facing IPv4 Application Load Balancer across the two public subnets behind `enable_alb`, with `drop_invalid_header_fields = true`, permanent HTTP 80 to HTTPS 443 redirect, TLS 1.3 security policy `ELBSecurityPolicy-TLS13-1-2-2021-06`, and health checks against Bitwarden Lite `/alive` on port `8080`.
- Dedicated SSE-S3 AES256 ALB access logs S3 bucket with Block Public Access, versioning, TLS-only policy, 30-day expiration, and the single-resource CloudFormation bucket option for AWS Academy Learner Lab compatibility.
- Free DNS-validated ACM public certificate exporting the validation CNAME record and recommended zone-apex DNS CAA record for external registrars.

## FinOps budget note

An internet-facing ALB across two subnets incurs about 16.50 USD per 30 days for ALB hours plus 7.20 USD per 30 days for two public IPv4 addresses, totaling about 23.70 USD per 30 days or 0.79 USD per day even while EC2 instances are stopped. Combined with EC2, NAT, EBS, KMS, and Config, running 24/7 for a full 30 days reaches about 52.67 USD. To stay safely inside the hard 50 USD course ceiling, set `enable_alb = false` in `terraform.tfvars` between active work or demo days. Pausing the ALB preserves the EC2 host, vault EBS data, ACM certificate, and log bucket.

## Two-step ACM bootstrap with an external DNS registrar

Use a dedicated subdomain such as `vault.<your-domain>` because DNS standards forbid placing a CNAME record on a zone apex or combining a CNAME and CAA record on the same hostname:

1. Set `bitwarden_domain` to your real subdomain and set `enable_https_listener = false` in local `terraform.tfvars`, then run `terraform apply`.
2. At Namecheap or deSEC, add the ACM validation CNAME from `compute_acm_dns_validation_records` and point `vault.<your-domain>` as a CNAME to `compute_alb_dns_name`. On Namecheap, enter only the relative host label without repeating the root domain suffix. Add the CAA record `0 issue "amazon.com"` on the zone apex, such as `@` on Namecheap.
3. Set `enable_https_listener = true` and run `terraform apply` again to complete ACM validation and attach the HTTPS 443 listener.
4. If an ACM certificate expires before DNS validation completes after 72 hours, replace it with `terraform apply -replace='module.compute.aws_acm_certificate.this[0]'`.

## Teardown order in Learner Lab mode

CloudFormation cannot delete a non-empty versioned S3 bucket when `create_bucket_with_cloudformation = true`:

1. Set `enable_alb = false` and run `terraform apply`, then wait a few minutes for final ALB access log delivery.
2. Delete all object versions and delete markers from the ALB logs bucket, for example with boto3 `boto3.resource("s3").Bucket(name).object_versions.delete()`.
3. Run `terraform destroy`.

## Integration contract for app deployment

- Use official Bitwarden Lite `ghcr.io/bitwarden/lite` with a pinned image tag, publishing `8080:8080` with TLS terminated at the ALB and `BW_REAL_IPS` set to the public subnet CIDRs.
- Deploy `docker-compose.yml` under `/opt/bitwarden/` and fetch secrets from SSM Parameter Store as root via SSM Run Command so containers and non-root shell users never access IMDS credentials.
- Confirm that `/var/lib/bitwarden-bootstrap-complete` exists before deploying containers.

## Key inputs

| Name | Default | Purpose |
| --- | --- | --- |
| `name_prefix` | required | Prefix for compute resource names, max 28 characters |
| `vpc_id` | required | Custom VPC ID |
| `public_subnet_ids` | required | Two public subnet IDs for the ALB |
| `private_subnet_id` | required | Private application subnet ID for the EC2 host |
| `alb_security_group_id` | required | Security Group attached to the ALB |
| `bitwarden_security_group_id` | required | Security Group attached to the Bitwarden EC2 host |
| `instance_profile_name` | required | IAM instance profile for SSM and workload access |
| `domain_name` | required | Public subdomain for ACM TLS certificate |
| `instance_type` | `t3.small` | EC2 instance type for Bitwarden Lite |
| `ebs_volume_size_gb` | `20` | Encrypted `gp3` root EBS size in GiB |
| `app_port` | `8080` | Internal HTTP port on the Bitwarden host |
| `enable_alb` | `true` | Provision the ALB, target group, and listeners |
| `enable_https_listener` | `true` | Attach the HTTPS 443 listener after ACM validation |
| `create_bucket_with_cloudformation` | `false` | Use the Learner Lab CloudFormation bare bucket workaround |
| `bitwarden_uid`, `bitwarden_gid` | `911` | Owner UID and GID for `/opt/bitwarden/bwdata`, `logs`, and `backups` |

## Key outputs

- `instance_id`, `instance_private_ip`, `root_volume_id`
- `alb_arn`, `alb_arn_suffix`, `alb_dns_name`, `alb_zone_id`
- `target_group_arn`, `target_group_arn_suffix`
- `alb_logs_bucket_name`
- `acm_certificate_arn`, `acm_dns_validation_records`, `recommended_dns_caa_record`

# VPC module

Owner: Ops and Support.

This module provisions the custom IPv4 network layer for self-hosted Bitwarden Unified within the 50 USD course budget:

- Custom IPv4 VPC with DNS support enabled, IPv6 disabled, and empty default Security Group, default route table, and default Network ACL.
- Two public subnets and two private application subnets spread across two Availability Zones with `map_public_ip_on_launch = false`.
- Internet Gateway for public subnets and a `t4g.nano` `fck-nat` NAT instance with standard CPU credits, an Elastic IP, IMDSv2 enforced, no IAM instance profile by default, and an encrypted 8 GiB `gp3` root volume for private subnet egress.
- Free S3 Gateway VPC Endpoint with a restrictive endpoint policy for same-region S3 traffic that limits S3 writes to this AWS account, denies non-TLS requests, and permits read-only access to AWS regional repository and agent buckets. Cross-region S3 or external HTTPS destinations remain governed by the NAT egress rules.
- Three chained Security Groups, `sg-alb`, `sg-bitwarden`, and `sg-nat`, with zero SSH or RDP rules.
- Two custom Network ACLs, `nacl-public` and `nacl-private`, that explicitly deny inbound TCP 22 and 3389 and allow ephemeral return traffic across ports `1024-65535`.

## Key inputs

| Name | Default | Purpose |
| --- | --- | --- |
| `name_prefix` | required | Prefix for all resource names |
| `vpc_cidr` | required | Primary IPv4 VPC CIDR block, for example `10.10.0.0/16` |
| `availability_zones` | required | Two Availability Zones for public and private subnets |
| `allowed_cidrs` | `[]` | Client IPv4 CIDRs permitted on ALB TCP 443 and TCP 80 redirect |
| `bitwarden_app_port` | `8080` | Container HTTP port forwarded from `sg-alb` to `sg-bitwarden` |
| `nat_instance_type` | `t4g.nano` | Instance type for `fck-nat` |
| `nat_ami_id` | `null` | Optional AMI override for the NAT instance |
| `nat_instance_profile_name` | `null` | Optional instance profile for SSM access to the NAT instance |

## Key outputs

- `vpc_id`, `vpc_cidr_block`
- `public_subnet_ids`, `private_subnet_ids`
- `alb_security_group_id`, `bitwarden_security_group_id`, `nat_security_group_id`
- `bitwarden_app_port`
- `nat_instance_id`, `nat_public_ip`
- `s3_vpc_endpoint_id`
- `public_route_table_id`, `private_route_table_id`
- `public_nacl_id`, `private_nacl_id`

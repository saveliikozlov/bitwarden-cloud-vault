# Security Group chain using SG-to-SG references:
# allowed_cidrs -> sg-alb (443, 80 redirect) -> sg-bitwarden (app port) -> sg-nat (443, 587) -> internet.
# No SSH (22) or RDP (3389) rules exist anywhere; host administration uses SSM Session Manager.

resource "aws_security_group" "alb" {
  #checkov:skip=CKV2_AWS_5:Attached to the Application Load Balancer in infra/modules/compute.
  name        = "${var.name_prefix}-sg-alb"
  description = "Application Load Balancer: allow HTTPS and HTTP redirect only from approved CIDRs"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-alb"
  }
}

resource "aws_security_group" "bitwarden" {
  #checkov:skip=CKV2_AWS_5:Attached to the Bitwarden Unified EC2 instance in infra/modules/compute.
  name        = "${var.name_prefix}-sg-bitwarden"
  description = "Bitwarden EC2 host: accept application port only from sg-alb, egress only HTTPS, SMTP, DNS, and NTP"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-bitwarden"
  }
}

resource "aws_security_group" "nat" {
  name        = "${var.name_prefix}-sg-nat"
  description = "Budget fck-nat instance: accept HTTPS and SMTP only from sg-bitwarden"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-nat"
  }
}

# ---------------------------------------------------------------- sg-alb rules
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  for_each = toset(var.allowed_cidrs)

  security_group_id = aws_security_group.alb.id
  description       = "Allow HTTPS from approved client CIDR"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_ingress_rule" "alb_http_redirect" {
  #checkov:skip=CKV_AWS_260:Port 80 is restricted to allowed_cidrs and serves only an HTTP 301 redirect to HTTPS on the ALB.
  for_each = toset(var.allowed_cidrs)

  security_group_id = aws_security_group.alb.id
  description       = "Allow HTTP from approved client CIDR for 301 redirect to HTTPS only"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "alb_to_bitwarden" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward traffic from ALB to Bitwarden application port"
  ip_protocol                  = "tcp"
  from_port                    = var.bitwarden_app_port
  to_port                      = var.bitwarden_app_port
  referenced_security_group_id = aws_security_group.bitwarden.id
}

# ---------------------------------------------------------------- sg-bitwarden rules
resource "aws_vpc_security_group_ingress_rule" "bitwarden_from_alb" {
  security_group_id            = aws_security_group.bitwarden.id
  description                  = "Accept Bitwarden application traffic only from sg-alb"
  ip_protocol                  = "tcp"
  from_port                    = var.bitwarden_app_port
  to_port                      = var.bitwarden_app_port
  referenced_security_group_id = aws_security_group.alb.id
}

# Port-scoped TCP 443 egress for SSM, CloudWatch, S3 Gateway Endpoint, OS patching, and ghcr.io container pulls.
# trivy:ignore:AVD-AWS-0104
resource "aws_vpc_security_group_egress_rule" "bitwarden_https" {
  #checkov:skip=CKV_AWS_382:Outbound TCP 443 is required for SSM Session Manager, CloudWatch, S3 Gateway Endpoint, OS updates, and container pulls.
  security_group_id = aws_security_group.bitwarden.id
  description       = "Allow outbound HTTPS for SSM, CloudWatch, S3 Gateway Endpoint, updates, and container pulls"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Port-scoped TCP 587 egress for Bitwarden SMTP STARTTLS relay delivery.
# trivy:ignore:AVD-AWS-0104
resource "aws_vpc_security_group_egress_rule" "bitwarden_smtp" {
  #checkov:skip=CKV_AWS_382:Outbound TCP 587 is required for external SMTP relay delivery with STARTTLS.
  security_group_id = aws_security_group.bitwarden.id
  description       = "Allow outbound SMTP STARTTLS to external mail relay"
  ip_protocol       = "tcp"
  from_port         = 587
  to_port           = 587
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "bitwarden_dns_udp" {
  security_group_id = aws_security_group.bitwarden.id
  description       = "Allow UDP DNS queries only to the VPC DNS resolver"
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = local.vpc_dns_cidr
}

resource "aws_vpc_security_group_egress_rule" "bitwarden_dns_tcp" {
  security_group_id = aws_security_group.bitwarden.id
  description       = "Allow TCP DNS queries only to the VPC DNS resolver"
  ip_protocol       = "tcp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = local.vpc_dns_cidr
}

resource "aws_vpc_security_group_egress_rule" "bitwarden_ntp" {
  security_group_id = aws_security_group.bitwarden.id
  description       = "Document NTP access to AWS Time Sync Service (link-local traffic bypasses SG filtering)"
  ip_protocol       = "udp"
  from_port         = 123
  to_port           = 123
  cidr_ipv4         = "169.254.169.123/32"
}

# ---------------------------------------------------------------- sg-nat rules
resource "aws_vpc_security_group_ingress_rule" "nat_https_from_bitwarden" {
  security_group_id            = aws_security_group.nat.id
  description                  = "Accept outbound HTTPS traffic for NAT forwarding only from sg-bitwarden"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.bitwarden.id
}

resource "aws_vpc_security_group_ingress_rule" "nat_smtp_from_bitwarden" {
  security_group_id            = aws_security_group.nat.id
  description                  = "Accept outbound SMTP traffic for NAT forwarding only from sg-bitwarden"
  ip_protocol                  = "tcp"
  from_port                    = 587
  to_port                      = 587
  referenced_security_group_id = aws_security_group.bitwarden.id
}

# Port-scoped TCP 443 egress required for NAT forwarding and SSM endpoints.
# trivy:ignore:AVD-AWS-0104
resource "aws_vpc_security_group_egress_rule" "nat_https" {
  #checkov:skip=CKV_AWS_382:NAT instance must forward HTTPS traffic from private subnets and reach SSM endpoints.
  security_group_id = aws_security_group.nat.id
  description       = "Forward HTTPS traffic to the internet and reach SSM endpoints"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Port-scoped TCP 587 egress required to forward Bitwarden SMTP STARTTLS traffic.
# trivy:ignore:AVD-AWS-0104
resource "aws_vpc_security_group_egress_rule" "nat_smtp" {
  #checkov:skip=CKV_AWS_382:NAT instance must forward Bitwarden SMTP STARTTLS traffic to external mail relays.
  security_group_id = aws_security_group.nat.id
  description       = "Forward Bitwarden SMTP STARTTLS traffic to external mail relays"
  ip_protocol       = "tcp"
  from_port         = 587
  to_port           = 587
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "nat_dns_udp" {
  security_group_id = aws_security_group.nat.id
  description       = "Allow UDP DNS queries only to the VPC DNS resolver"
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = local.vpc_dns_cidr
}

resource "aws_vpc_security_group_egress_rule" "nat_dns_tcp" {
  security_group_id = aws_security_group.nat.id
  description       = "Allow TCP DNS queries only to the VPC DNS resolver"
  ip_protocol       = "tcp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = local.vpc_dns_cidr
}

resource "aws_vpc_security_group_egress_rule" "nat_ntp" {
  security_group_id = aws_security_group.nat.id
  description       = "Document NTP access to AWS Time Sync Service (link-local traffic bypasses SG filtering)"
  ip_protocol       = "udp"
  from_port         = 123
  to_port           = 123
  cidr_ipv4         = "169.254.169.123/32"
}

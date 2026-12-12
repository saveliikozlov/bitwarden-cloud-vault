# Stateless subnet-level defense in depth (lecture 6).
# The VPC default NACL is stripped of all rules so no subnet can fall back to allow-all.
# Both custom NACLs explicitly deny inbound TCP 22 and 3389 at rules 50 and 60 before any allow rules,
# and permit ephemeral return traffic across 1024-65535 so fck-nat and Docker MASQUERADE port rewrites work.
# Amazon DNS (VPC +2) and Time Sync (169.254.169.123) bypass NACLs in AWS, so no NACL rules are spent on them.

locals {
  allowed_cidr_map = { for idx, cidr in var.allowed_cidrs : idx => cidr }
}

resource "aws_default_network_acl" "this" {
  default_network_acl_id = aws_vpc.this.default_network_acl_id

  tags = {
    Name = "${var.name_prefix}-default-nacl-unused"
  }

  # Subnets are associated explicitly with the custom public and private NACLs below.
  lifecycle {
    ignore_changes = [subnet_ids]
  }
}

# ---------------------------------------------------------------- Public NACL
resource "aws_network_acl" "public" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.public[*].id

  tags = {
    Name = "${var.name_prefix}-nacl-public"
    Tier = "public"
  }
}

resource "aws_network_acl_rule" "public_in_deny_ssh" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 50
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 22
  to_port        = 22
}

resource "aws_network_acl_rule" "public_in_deny_rdp" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 60
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 3389
  to_port        = 3389
}

resource "aws_network_acl_rule" "public_in_alb_https" {
  for_each = local.allowed_cidr_map

  network_acl_id = aws_network_acl.public.id
  rule_number    = 100 + tonumber(each.key)
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "public_in_alb_http" {
  for_each = local.allowed_cidr_map

  network_acl_id = aws_network_acl.public.id
  rule_number    = 200 + tonumber(each.key)
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value
  from_port      = 80
  to_port        = 80
}

resource "aws_network_acl_rule" "public_in_nat_https" {
  count = 2

  network_acl_id = aws_network_acl.public.id
  rule_number    = 300 + count.index
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.private_subnet_cidrs[count.index]
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "public_in_nat_smtp" {
  count = 2

  network_acl_id = aws_network_acl.public.id
  rule_number    = 310 + count.index
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.private_subnet_cidrs[count.index]
  from_port      = 587
  to_port        = 587
}

resource "aws_network_acl_rule" "public_in_vpc_ephemeral_tcp" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 400
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = var.vpc_cidr
  from_port      = 1024
  to_port        = 65535
}

# Explicit deny rules 50 (TCP 22) and 60 (TCP 3389) are evaluated before this ephemeral return rule.
# trivy:ignore:AVD-AWS-0105
resource "aws_network_acl_rule" "public_in_internet_ephemeral_tcp" {
  #checkov:skip=CKV_AWS_231:Explicit higher-priority DENY rule 60 blocks TCP 3389 before ephemeral return traffic (1024-65535) is evaluated.
  network_acl_id = aws_network_acl.public.id
  rule_number    = 410
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}

resource "aws_network_acl_rule" "public_out_https" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 100
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "public_out_smtp" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 110
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 587
  to_port        = 587
}

resource "aws_network_acl_rule" "public_out_alb_to_private" {
  count = 2

  network_acl_id = aws_network_acl.public.id
  rule_number    = 120 + count.index
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.private_subnet_cidrs[count.index]
  from_port      = var.bitwarden_app_port
  to_port        = var.bitwarden_app_port
}

resource "aws_network_acl_rule" "public_out_ephemeral_tcp" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 200
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}

# ---------------------------------------------------------------- Private NACL
resource "aws_network_acl" "private" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.private[*].id

  tags = {
    Name = "${var.name_prefix}-nacl-private"
    Tier = "private"
  }
}

resource "aws_network_acl_rule" "private_in_deny_ssh" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 50
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 22
  to_port        = 22
}

resource "aws_network_acl_rule" "private_in_deny_rdp" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 60
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 3389
  to_port        = 3389
}

resource "aws_network_acl_rule" "private_in_alb_app_port" {
  count = 2

  network_acl_id = aws_network_acl.private.id
  rule_number    = 100 + count.index
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.public_subnet_cidrs[count.index]
  from_port      = var.bitwarden_app_port
  to_port        = var.bitwarden_app_port
}

# Explicit deny rules 50 (TCP 22) and 60 (TCP 3389) are evaluated before this ephemeral return rule.
# trivy:ignore:AVD-AWS-0105
resource "aws_network_acl_rule" "private_in_ephemeral_tcp" {
  #checkov:skip=CKV_AWS_231:Explicit higher-priority DENY rule 60 blocks TCP 3389 before ephemeral return traffic (1024-65535) is evaluated.
  network_acl_id = aws_network_acl.private.id
  rule_number    = 200
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}

resource "aws_network_acl_rule" "private_out_https" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 100
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "private_out_smtp" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 110
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 587
  to_port        = 587
}

resource "aws_network_acl_rule" "private_out_ephemeral_to_public" {
  count = 2

  network_acl_id = aws_network_acl.private.id
  rule_number    = 200 + count.index
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.public_subnet_cidrs[count.index]
  from_port      = 1024
  to_port        = 65535
}

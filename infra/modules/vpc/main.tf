data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

data "aws_default_tags" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  # AWS VPC DNS resolver always sits at base network address + 2 (10.10.0.2 for 10.10.0.0/16).
  vpc_dns_cidr = "${cidrhost(var.vpc_cidr, 2)}/32"

  # Derived /24 subnets match 10.10.1.0/24, 10.10.2.0/24, 10.10.11.0/24, and 10.10.12.0/24 for 10.10.0.0/16.
  public_subnet_cidrs  = [cidrsubnet(var.vpc_cidr, 8, 1), cidrsubnet(var.vpc_cidr, 8, 2)]
  private_subnet_cidrs = [cidrsubnet(var.vpc_cidr, 8, 11), cidrsubnet(var.vpc_cidr, 8, 12)]

  # Official AWS regional S3 buckets for AL2023 repos, SSM Agent, Patch Manager, Distributor, and CloudWatch Agent.
  aws_managed_s3_repo_and_agent_arns = [
    "arn:${local.partition}:s3:::al2023-repos-${local.region}-*/*",
    "arn:${local.partition}:s3:::aws-ssm-${local.region}/*",
    "arn:${local.partition}:s3:::amazon-ssm-${local.region}/*",
    "arn:${local.partition}:s3:::amazon-ssm-packages-${local.region}/*",
    "arn:${local.partition}:s3:::aws-ssm-distributor-file-${local.region}/*",
    "arn:${local.partition}:s3:::aws-ssm-document-attachments-${local.region}/*",
    "arn:${local.partition}:s3:::aws-windows-downloads-${local.region}/*",
    "arn:${local.partition}:s3:::${local.region}-birdwatcher-prod/*",
    "arn:${local.partition}:s3:::patch-baseline-snapshot-${local.region}/*",
    "arn:${local.partition}:s3:::amazoncloudwatch-agent-${local.region}/*",
    "arn:${local.partition}:s3:::prod-${local.region}-starport-layer-bucket/*",
  ]
}

# Custom IPv4-only VPC (lecture 6: IPv6 disabled unless explicitly required).
# VPC Flow Logs in REJECT mode are provisioned in infra/modules/ops-monitoring.
# trivy:ignore:AVD-AWS-0178
resource "aws_vpc" "this" {
  #checkov:skip=CKV2_AWS_11:VPC Flow Logs (REJECT mode) are provisioned in infra/modules/ops-monitoring.
  cidr_block                       = var.vpc_cidr
  enable_dns_support               = true
  enable_dns_hostnames             = true
  assign_generated_ipv6_cidr_block = false

  tags = {
    Name = "${var.name_prefix}-vpc"
  }
}

# Strip all ingress and egress rules from the VPC default security group (CIS 5.3, lecture 6).
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-default-sg-unused"
  }
}

# Keep the VPC default route table empty so every subnet uses an explicit route table.
resource "aws_default_route_table" "this" {
  default_route_table_id = aws_vpc.this.default_route_table_id
  route                  = []

  tags = {
    Name = "${var.name_prefix}-default-rt-unused"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-igw"
  }
}

resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-public-az${count.index + 1}"
    Tier = "public"
  }
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.private_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-private-app-az${count.index + 1}"
    Tier = "private"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-rt-public"
    Tier = "public"
  }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-rt-private"
    Tier = "private"
  }
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# Restrictive S3 Gateway Endpoint policy for same-region S3 traffic:
# - Writes are allowed only to buckets owned by this AWS account by principals in this account.
# - Read-only access to AWS regional package and agent buckets has no PrincipalAccount condition
#   because AL2023 dnf, SSM Agent, CloudWatch Agent, and Patch Manager use unsigned or AWS-signed URLs.
# - Non-TLS requests are explicitly denied.
data "aws_iam_policy_document" "s3_endpoint" {
  #checkov:skip=CKV_AWS_108:Reads are restricted to this AWS account's buckets and AWS regional package/agent buckets.
  #checkov:skip=CKV_AWS_111:Writes are restricted by both aws:PrincipalAccount and aws:ResourceAccount to this account.
  #checkov:skip=CKV_AWS_356:Account boundary is enforced through aws:ResourceAccount and aws:PrincipalAccount conditions.
  statement {
    sid    = "AllowOwnAccountS3Access"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
      "s3:ListBucket",
      "s3:ListBucketVersions",
      "s3:GetBucketLocation",
    ]
    resources = ["arn:${local.partition}:s3:::*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "AllowAwsRegionalRepoAndAgentBuckets"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = local.aws_managed_s3_repo_and_agent_arns

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id, aws_route_table.public.id]
  policy            = data.aws_iam_policy_document.s3_endpoint.json

  tags = {
    Name = "${var.name_prefix}-s3-gateway-endpoint"
  }
}

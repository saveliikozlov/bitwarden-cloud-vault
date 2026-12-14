# Budget NAT instance replacing managed NAT Gateway (7.39 USD vs 36.50 USD per month, lecture 6).
# Uses the official fck-nat AL2023 AMI (owner 568608671756) on t4g.nano with standard CPU credits,
# IMDSv2 enforced, and an encrypted 8 GiB gp3 root volume (AWS-managed aws/ebs key per KMS separation of duties).

data "aws_ec2_instance_type" "nat" {
  count = var.nat_ami_id == null ? 1 : 0

  instance_type = var.nat_instance_type
}

locals {
  nat_architecture = var.nat_ami_id == null ? (
    contains(data.aws_ec2_instance_type.nat[0].supported_architectures, "arm64") ? "arm64" : "x86_64"
  ) : null
}

data "aws_ami" "fck_nat" {
  count = var.nat_ami_id == null ? 1 : 0

  most_recent = true
  owners      = ["568608671756"]

  filter {
    name   = "name"
    values = ["fck-nat-al2023-*-${local.nat_architecture}-ebs"]
  }

  filter {
    name   = "architecture"
    values = [local.nat_architecture]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "nat" {
  #checkov:skip=CKV_AWS_126:Detailed 1-minute CloudWatch monitoring is disabled to stay within the 50 USD FinOps budget.
  ami                         = coalesce(var.nat_ami_id, try(data.aws_ami.fck_nat[0].id, null))
  instance_type               = var.nat_instance_type
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nat.id]
  associate_public_ip_address = false
  source_dest_check           = false
  ebs_optimized               = true
  monitoring                  = false
  iam_instance_profile        = var.nat_instance_profile_name

  # Cap burstable T-family CPU credits to prevent unexpected surplus credit charges above the 50 USD budget.
  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    encrypted             = true
    delete_on_termination = true
  }

  # Propagate mandatory cost-allocation tags to the root EBS volume for AWS Config required-tags compliance.
  volume_tags = merge(
    data.aws_default_tags.current.tags,
    {
      Name = "${var.name_prefix}-nat-root"
    },
  )

  tags = {
    Name = "${var.name_prefix}-nat-instance"
    Role = "nat"
  }

  lifecycle {
    # Ignore AMI refreshes and associate_public_ip_address, which AWS flips to true once aws_eip_association attaches the EIP.
    ignore_changes = [ami, associate_public_ip_address]
  }
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-nat-eip"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_eip_association" "nat" {
  instance_id   = aws_instance.nat.id
  allocation_id = aws_eip.nat.id
}

resource "aws_route" "private_nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = aws_instance.nat.primary_network_interface_id
}

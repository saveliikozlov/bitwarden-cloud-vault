# Bitwarden Unified EC2 host on Amazon Linux 2023 inside a private subnet.
# No public IP, no SSH key pair; managed through SSM Session Manager only.
# EBS root volume uses AWS-managed aws/ebs encryption per KMS separation of duties (see infra/modules/kms/main.tf).

data "aws_ec2_instance_type" "bitwarden" {
  instance_type = var.instance_type
}

locals {
  instance_architecture = contains(data.aws_ec2_instance_type.bitwarden.supported_architectures, "arm64") ? "arm64" : "x86_64"
  compose_arch          = local.instance_architecture == "arm64" ? "aarch64" : "x86_64"
  compose_sha256        = var.docker_compose_sha256[local.compose_arch]
}

# Match standard Amazon Linux 2023 AMIs (al2023-ami-2023.*) and exclude minimal variants that lack SSM Agent.
data "aws_ami" "al2023" {
  count = var.ami_id == null ? 1 : 0

  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-${local.instance_architecture}"]
  }

  filter {
    name   = "architecture"
    values = [local.instance_architecture]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

resource "aws_instance" "bitwarden" {
  #checkov:skip=CKV_AWS_126:Detailed 1-minute CloudWatch monitoring is disabled to stay within the 50 USD FinOps budget; CloudWatch Agent collects memory and disk metrics.
  ami                         = coalesce(var.ami_id, try(data.aws_ami.al2023[0].id, null))
  instance_type               = var.instance_type
  subnet_id                   = var.private_subnet_id
  vpc_security_group_ids      = [var.bitwarden_security_group_id]
  associate_public_ip_address = false
  ebs_optimized               = true
  monitoring                  = false
  iam_instance_profile        = var.instance_profile_name

  # Cap burstable T-family CPU credits to avoid unexpected surplus credit charges above the 50 USD ceiling.
  credit_specification {
    cpu_credits = "standard"
  }

  # IMDSv2 with hop limit 1 blocks Docker containers from fetching host IAM credentials from IMDS.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.ebs_volume_size_gb
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/templates/user-data.sh.tftpl", {
    docker_compose_version = var.docker_compose_version
    compose_arch           = local.compose_arch
    compose_sha256         = local.compose_sha256
    bitwarden_uid          = var.bitwarden_uid
    bitwarden_gid          = var.bitwarden_gid
  })
  user_data_replace_on_change = false

  # Propagate mandatory tags and Backup = true to the root EBS volume for AWS Config and AWS Backup selection.
  volume_tags = merge(
    data.aws_default_tags.current.tags,
    var.stateful_tags,
    {
      Name = "${var.name_prefix}-bitwarden-root"
    },
  )

  tags = merge(
    var.stateful_tags,
    {
      Name = "${var.name_prefix}-bitwarden"
      Role = "bitwarden"
    },
  )

  lifecycle {
    # Ignore AMI refreshes and user_data edits because cloud-init runs only once on first boot;
    # applying user_data changes in place would reboot a stateful vault host with no effect.
    ignore_changes = [ami, user_data]

    precondition {
      condition     = var.instance_profile_name != ""
      error_message = "instance_profile_name is empty: enable Learner Lab mode (LabInstanceProfile) or enable the IAM module (BitwardenEc2Role)."
    }
  }
}

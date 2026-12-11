# Ops and Support network module wiring.
# Kept in a separate file so Ops and Security root module changes do not conflict.

variable "enable_nat_ssm" {
  description = "Attach an IAM instance profile to the public-subnet NAT instance for SSM access. Default false treats the NAT instance as immutable and avoids placing broad LabRole credentials on an internet-facing host."
  type        = bool
  default     = false
}

module "vpc" {
  source = "./modules/vpc"

  name_prefix               = local.name_prefix
  vpc_cidr                  = var.vpc_cidr
  availability_zones        = var.availability_zones
  allowed_cidrs             = var.allowed_cidrs
  nat_instance_type         = var.nat_instance_type
  nat_instance_profile_name = var.enable_nat_ssm && var.use_learner_lab ? var.lab_instance_profile_name : null
}

output "network_vpc_id" {
  description = "Custom IPv4 VPC ID."
  value       = module.vpc.vpc_id
}

output "network_public_subnet_ids" {
  description = "Public subnet IDs across two Availability Zones."
  value       = module.vpc.public_subnet_ids
}

output "network_private_subnet_ids" {
  description = "Private application subnet IDs across two Availability Zones."
  value       = module.vpc.private_subnet_ids
}

output "network_alb_security_group_id" {
  description = "Security Group ID for the Application Load Balancer."
  value       = module.vpc.alb_security_group_id
}

output "network_bitwarden_security_group_id" {
  description = "Security Group ID for the Bitwarden Unified EC2 instance."
  value       = module.vpc.bitwarden_security_group_id
}

output "network_nat_public_ip" {
  description = "Elastic IP assigned to the fck-nat instance."
  value       = module.vpc.nat_public_ip
}

output "network_s3_vpc_endpoint_id" {
  description = "S3 Gateway VPC Endpoint ID."
  value       = module.vpc.s3_vpc_endpoint_id
}

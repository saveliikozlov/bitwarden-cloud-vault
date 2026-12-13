# Ops and Support compute module wiring.
# Kept in a separate file so Ops and Security root module changes do not conflict.

variable "enable_alb" {
  description = "Provision the Application Load Balancer, target group, and listeners. Set false between active work or demo days to avoid ~0.79 USD/day in ALB and IPv4 charges."
  type        = bool
  default     = true
}

variable "enable_https_listener" {
  description = "Wait for ACM DNS validation and attach the ALB HTTPS 443 listener. Set false only on the first apply before adding the external DNS validation CNAME."
  type        = bool
  default     = true
}

variable "acm_certificate_arn" {
  description = "Optional pre-validated ACM certificate ARN. When null, Terraform requests a DNS-validated certificate for bitwarden_domain."
  type        = string
  default     = null
}

locals {
  bitwarden_instance_profile_name = try(
    coalesce(
      var.use_learner_lab ? data.aws_iam_instance_profile.lab[0].name : null,
      module.iam.ec2_instance_profile_name,
    ),
    "",
  )
}

module "compute" {
  source = "./modules/compute"

  name_prefix                       = local.name_prefix
  vpc_id                            = module.vpc.vpc_id
  public_subnet_ids                 = module.vpc.public_subnet_ids
  private_subnet_id                 = module.vpc.private_subnet_ids[0]
  alb_security_group_id             = module.vpc.alb_security_group_id
  bitwarden_security_group_id       = module.vpc.bitwarden_security_group_id
  instance_type                     = var.bitwarden_instance_type
  ebs_volume_size_gb                = var.bitwarden_ebs_volume_size_gb
  instance_profile_name             = local.bitwarden_instance_profile_name
  app_port                          = module.vpc.bitwarden_app_port
  domain_name                       = var.bitwarden_domain
  acm_certificate_arn               = var.acm_certificate_arn
  enable_alb                        = var.enable_alb
  enable_https_listener             = var.enable_https_listener
  create_bucket_with_cloudformation = var.use_learner_lab
  stateful_tags                     = local.stateful_tags
}

output "compute_instance_id" {
  description = "EC2 instance ID of the Bitwarden Unified host."
  value       = module.compute.instance_id
}

output "compute_instance_private_ip" {
  description = "Private IPv4 address of the Bitwarden Unified host."
  value       = module.compute.instance_private_ip
}

output "compute_root_volume_id" {
  description = "Encrypted gp3 root EBS volume ID of the Bitwarden host."
  value       = module.compute.root_volume_id
}

output "compute_alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer, or null when enable_alb is false."
  value       = module.compute.alb_dns_name
}

output "compute_alb_arn_suffix" {
  description = "ALB ARN suffix for CloudWatch alarms and dashboard dimensions, or null when enable_alb is false."
  value       = module.compute.alb_arn_suffix
}

output "compute_target_group_arn_suffix" {
  description = "Target group ARN suffix for CloudWatch alarms and dashboard dimensions, or null when enable_alb is false."
  value       = module.compute.target_group_arn_suffix
}

output "compute_alb_logs_bucket" {
  description = "S3 bucket storing SSE-S3 encrypted ALB access logs."
  value       = module.compute.alb_logs_bucket_name
}

output "compute_acm_certificate_arn" {
  description = "Active ACM certificate ARN."
  value       = module.compute.acm_certificate_arn
}

output "compute_acm_dns_validation_records" {
  description = "DNS CNAME records to configure at the external DNS registrar for ACM validation."
  value       = module.compute.acm_dns_validation_records
}

output "compute_recommended_dns_caa_record" {
  description = "Recommended DNS CAA record for the zone apex restricting certificate issuance to Amazon Trust Services."
  value       = module.compute.recommended_dns_caa_record
}

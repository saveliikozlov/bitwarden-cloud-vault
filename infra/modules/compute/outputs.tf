output "instance_id" {
  description = "EC2 instance ID of the Bitwarden Unified host."
  value       = aws_instance.bitwarden.id
}

output "instance_private_ip" {
  description = "Private IPv4 address of the Bitwarden Unified host."
  value       = aws_instance.bitwarden.private_ip
}

output "root_volume_id" {
  description = "Encrypted gp3 root EBS volume ID for backup and snapshot verification."
  value       = aws_instance.bitwarden.root_block_device[0].volume_id
}

output "alb_arn" {
  description = "ARN of the Bitwarden Application Load Balancer, or null when enable_alb is false."
  value       = try(aws_lb.this[0].arn, null)
}

output "alb_arn_suffix" {
  description = "ARN suffix of the Application Load Balancer for CloudWatch metric dimensions, or null when enable_alb is false."
  value       = try(aws_lb.this[0].arn_suffix, null)
}

output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer to point a subdomain CNAME at, or null when enable_alb is false."
  value       = try(aws_lb.this[0].dns_name, null)
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the Application Load Balancer, or null when enable_alb is false."
  value       = try(aws_lb.this[0].zone_id, null)
}

output "target_group_arn" {
  description = "ARN of the Bitwarden ALB target group, or null when enable_alb is false."
  value       = try(aws_lb_target_group.bitwarden[0].arn, null)
}

output "target_group_arn_suffix" {
  description = "ARN suffix of the Bitwarden ALB target group for CloudWatch metric dimensions, or null when enable_alb is false."
  value       = try(aws_lb_target_group.bitwarden[0].arn_suffix, null)
}

output "alb_logs_bucket_name" {
  description = "S3 bucket name storing SSE-S3 encrypted ALB access logs."
  value       = local.alb_logs_bucket_id
}

output "acm_certificate_arn" {
  description = "ARN of the active ACM TLS certificate, or null when certificate creation is disabled."
  value       = local.effective_certificate_arn
}

output "acm_dns_validation_records" {
  description = "DNS CNAME records to add at the external DNS registrar for ACM certificate validation. On Namecheap, enter only the relative host label without the root domain suffix."
  value = var.create_acm_certificate && var.acm_certificate_arn == null ? [
    for dvo in aws_acm_certificate.this[0].domain_validation_options : {
      domain = dvo.domain_name
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      value  = dvo.resource_record_value
    }
  ] : []
}

output "recommended_dns_caa_record" {
  description = "Recommended DNS CAA record to place on the zone apex (for example @ on Namecheap), not on the vault subdomain that holds a CNAME record."
  value       = "0 issue \"amazon.com\""
}

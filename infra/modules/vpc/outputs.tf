output "vpc_id" {
  description = "Custom IPv4 VPC ID."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "Primary IPv4 CIDR block of the custom VPC."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "IDs of the two public subnets across Availability Zones."
  value       = aws_subnet.public[*].id

  depends_on = [
    aws_route.public_internet,
    aws_route_table_association.public,
    aws_network_acl.public,
  ]
}

output "private_subnet_ids" {
  description = "IDs of the two private application subnets across Availability Zones."
  value       = aws_subnet.private[*].id

  depends_on = [
    aws_route.private_nat,
    aws_eip_association.nat,
    aws_route_table_association.private,
    aws_vpc_endpoint.s3,
    aws_network_acl.private,
    aws_network_acl_rule.private_in_ephemeral_tcp,
    aws_network_acl_rule.private_out_https,
    aws_network_acl_rule.private_out_smtp,
    aws_vpc_security_group_egress_rule.bitwarden_https,
    aws_vpc_security_group_ingress_rule.nat_https_from_bitwarden,
    aws_vpc_security_group_egress_rule.nat_https,
  ]
}

output "public_subnet_cidrs" {
  description = "IPv4 CIDR blocks of the two public subnets."
  value       = aws_subnet.public[*].cidr_block
}

output "private_subnet_cidrs" {
  description = "IPv4 CIDR blocks of the two private subnets."
  value       = aws_subnet.private[*].cidr_block
}

output "alb_security_group_id" {
  description = "Security Group ID for the Application Load Balancer."
  value       = aws_security_group.alb.id
}

output "bitwarden_security_group_id" {
  description = "Security Group ID for the Bitwarden Unified EC2 host."
  value       = aws_security_group.bitwarden.id
}

output "nat_security_group_id" {
  description = "Security Group ID for the fck-nat NAT instance."
  value       = aws_security_group.nat.id
}

output "bitwarden_app_port" {
  description = "TCP port permitted from sg-alb to sg-bitwarden."
  value       = var.bitwarden_app_port
}

output "nat_instance_id" {
  description = "EC2 instance ID of the budget fck-nat NAT instance."
  value       = aws_instance.nat.id
}

output "nat_public_ip" {
  description = "Elastic IP address assigned to the NAT instance."
  value       = aws_eip.nat.public_ip
}

output "s3_vpc_endpoint_id" {
  description = "Gateway VPC Endpoint ID for private S3 traffic."
  value       = aws_vpc_endpoint.s3.id
}

output "public_route_table_id" {
  description = "Route table ID for public subnets."
  value       = aws_route_table.public.id
}

output "private_route_table_id" {
  description = "Route table ID for private subnets."
  value       = aws_route_table.private.id
}

output "public_nacl_id" {
  description = "Custom Network ACL ID attached to public subnets."
  value       = aws_network_acl.public.id
}

output "private_nacl_id" {
  description = "Custom Network ACL ID attached to private subnets."
  value       = aws_network_acl.private.id
}

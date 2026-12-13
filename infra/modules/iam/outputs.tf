output "security_role_arn" {
  description = "BitwardenSecurityRole ARN (KMS key administrator), null when IAM management is off."
  value       = var.enable_iam_management ? aws_iam_role.security[0].arn : null
}

output "ec2_role_arn" {
  description = "BitwardenEc2Role ARN (KMS key user), null when IAM management is off."
  value       = var.enable_iam_management ? aws_iam_role.ec2[0].arn : null
}

output "ec2_instance_profile_name" {
  description = "Instance profile for the Bitwarden host, null when IAM management is off (use LabInstanceProfile)."
  value       = var.enable_iam_management ? aws_iam_instance_profile.ec2[0].name : null
}

output "remediation_role_arn" {
  description = "Execution role for the auto-remediation Lambda, null when IAM management is off (use LabRole)."
  value       = var.enable_iam_management ? aws_iam_role.remediation[0].arn : null
}

output "github_plan_role_arn" {
  description = "Role for terraform plan in pull requests."
  value       = var.enable_iam_management ? aws_iam_role.github["plan"].arn : null
}

output "github_apply_role_arn" {
  description = "Role for terraform apply from main."
  value       = var.enable_iam_management ? aws_iam_role.github["apply"].arn : null
}

output "breakglass_role_arn" {
  description = "Emergency BreakGlassRole ARN."
  value       = var.enable_iam_management ? aws_iam_role.breakglass[0].arn : null
}

output "backup_role_arn" {
  description = "BitwardenBackupRole ARN for AWS Backup selections, null when IAM management is off (use LabRole)."
  value       = var.enable_iam_management ? aws_iam_role.backup[0].arn : null
}

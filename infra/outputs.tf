output "aws_account_id" {
  description = "Active AWS account ID."
  value       = data.aws_caller_identity.current.account_id
}

output "aws_region" {
  description = "Active AWS deployment region."
  value       = data.aws_region.current.name
}

output "name_prefix" {
  description = "Standard naming prefix for project AWS resources."
  value       = local.name_prefix
}

output "deployment_mode" {
  description = "Indicates whether Terraform targets AWS Academy Learner Lab or a standard AWS account."
  value       = var.use_learner_lab ? "learner-lab" : "standard-aws"
}

output "effective_features" {
  description = "Active feature flags resolved for the current environment."
  value       = local.effective_features
}

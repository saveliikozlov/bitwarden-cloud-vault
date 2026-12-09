data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_iam_role" "lab" {
  count = var.use_learner_lab ? 1 : 0
  name  = var.lab_role_name
}

data "aws_iam_instance_profile" "lab" {
  count = var.use_learner_lab ? 1 : 0
  name  = var.lab_instance_profile_name
}

# Module integration points by team role:
# - Ops and Support: modules/vpc, modules/compute, modules/backup, modules/ops-monitoring
# - Security Engineer: modules/iam, modules/kms, modules/security-monitoring

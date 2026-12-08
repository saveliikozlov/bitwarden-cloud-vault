locals {
  name_prefix = "${var.project_name}-${var.environment}"

  stateful_tags = {
    Backup = "true"
  }

  effective_features = {
    iam_management = !var.use_learner_lab && var.enable_iam_management
    kms_cmk        = var.enable_kms_cmk
    aws_config     = var.enable_aws_config
    guardduty      = var.enable_guardduty
    budgets        = var.enable_budgets
  }
}

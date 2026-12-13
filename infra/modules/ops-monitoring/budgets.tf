# FinOps monthly cost alert threshold via AWS Budgets (first 2 budgets are free).
# Sends email alerts at 50% actual, 90% actual, and 90% forecasted gross spend (excluding credits and refunds).
# AWS Budgets only alerts via email and resets on calendar month boundaries; lower monthly_budget_limit_usd
# across multi-month spans to track remaining project funds. Gated by enable_budgets for Learner Lab compatibility.

resource "aws_budgets_budget" "monthly_ceiling" {
  count = var.enable_budgets ? 1 : 0

  name         = "${var.name_prefix}-monthly-ceiling"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_types {
    include_credit = false
    include_refund = false
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 90
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 90
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }

  lifecycle {
    precondition {
      condition     = var.alert_email != ""
      error_message = "alert_email must be set in terraform.tfvars when enable_budgets is true."
    }
  }
}

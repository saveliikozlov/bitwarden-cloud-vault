data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

data "aws_default_tags" "current" {}

data "aws_elb_service_account" "this" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  alb_logs_bucket_name = "${var.name_prefix}-alb-logs-${local.account_id}"
  alb_logs_prefix      = "alb"
}

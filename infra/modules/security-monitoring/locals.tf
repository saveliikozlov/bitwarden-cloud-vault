data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  log_bucket_name = "${var.name_prefix}-security-logs-${local.account_id}"
  trail_name      = "${var.name_prefix}-trail"
  # Built as a string so the bucket policy does not depend on the trail (that would be a cycle).
  trail_arn = "arn:${local.partition}:cloudtrail:${local.region}:${local.account_id}:trail/${local.trail_name}"

  cloudtrail_prefix = "cloudtrail"
  config_prefix     = "config"

  use_cmk = var.kms_key_arn != null
}

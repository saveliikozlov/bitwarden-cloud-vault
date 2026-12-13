data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

data "aws_default_tags" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  # Matches backup_bucket_name expected by infra/security.tf and infra/modules/iam/workload-roles.tf.
  backup_bucket_name = "${var.name_prefix}-backups-${local.account_id}"
  use_cmk            = var.kms_key_arn != null
}

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  partition  = data.aws_partition.current.partition

  # Key Users may only use the key through these AWS services, never directly.
  key_user_via_services = [
    for svc in ["s3", "ssm", "ec2", "secretsmanager", "sns"] : "${svc}.${local.region}.amazonaws.com"
  ]
}

# Key policy with separation of duties (lectures 5 and 12).
# There is deliberately no "Enable IAM User Permissions" statement for the account root:
# identity policies alone cannot grant use of this key, only the principals listed here.
data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109:In a key policy Resource "*" means only this key; admins are listed explicitly.
  #checkov:skip=CKV_AWS_111:In a key policy Resource "*" means only this key; use is scoped by kms:ViaService and encryption context.
  #checkov:skip=CKV_AWS_356:Key policies cannot reference their own key ARN; "*" is the documented form.
  statement {
    sid       = "KeyAdministrators"
    effect    = "Allow"
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = var.key_admin_arns
    }

    # Lifecycle and policy management only. No Encrypt, Decrypt, ReEncrypt or GenerateDataKey.
    actions = [
      "kms:Create*",
      "kms:Describe*",
      "kms:Enable*",
      "kms:List*",
      "kms:Put*",
      "kms:Update*",
      "kms:Revoke*",
      "kms:Disable*",
      "kms:Get*",
      "kms:Delete*",
      "kms:TagResource",
      "kms:UntagResource",
      "kms:ScheduleKeyDeletion",
      "kms:CancelKeyDeletion",
      "kms:RotateKeyOnDemand",
    ]
  }

  statement {
    sid       = "KeyAdministratorsWriteOnlySecrets"
    effect    = "Allow"
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = var.key_admin_arns
    }

    # Admins can store a new SecureString value but can never read one back.
    actions = ["kms:Encrypt", "kms:GenerateDataKey"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${local.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "KeyAdministratorsReadAuditLogs"
    effect    = "Allow"
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = var.key_admin_arns
    }

    # Security can read CloudTrail log files, and only those.
    actions = ["kms:Decrypt", "kms:ReEncryptFrom"]

    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }
  }

  dynamic "statement" {
    for_each = length(var.key_user_arns) > 0 ? [1] : []

    content {
      sid       = "KeyUsersViaAwsServices"
      effect    = "Allow"
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.key_user_arns
      }

      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:DescribeKey",
      ]

      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = local.key_user_via_services
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.key_user_arns) > 0 ? [1] : []

    content {
      sid       = "KeyUsersGrantsForAwsResources"
      effect    = "Allow"
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.key_user_arns
      }

      actions = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]

      condition {
        test     = "Bool"
        variable = "kms:GrantIsForAWSResource"
        values   = ["true"]
      }
    }
  }

  statement {
    sid       = "CloudTrailEncryptLogs"
    effect    = "Allow"
    resources = ["*"]
    actions   = ["kms:GenerateDataKey*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "CloudTrailDescribeKey"
    effect    = "Allow"
    resources = ["*"]
    actions   = ["kms:DescribeKey"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }

  statement {
    sid       = "CloudWatchLogsEncryption"
    effect    = "Allow"
    resources = ["*"]
    actions   = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]

    principals {
      type        = "Service"
      identifiers = ["logs.${local.region}.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:*"]
    }
  }

  # AWS Config delivers configuration snapshots and history into the CMK-encrypted log bucket.
  dynamic "statement" {
    for_each = var.allow_config_delivery ? [1] : []

    content {
      sid       = "ConfigDeliveryToEncryptedBucket"
      effect    = "Allow"
      resources = ["*"]
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]

      # With the service-linked role, Config writes to S3 and KMS as the service principal.
      principals {
        type        = "Service"
        identifiers = ["config.amazonaws.com"]
      }

      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [local.account_id]
      }
    }
  }

  # EventBridge and CloudWatch alarms publish to the encrypted security SNS topic.
  # This is why the topic cannot use the AWS-managed aws/sns key.
  statement {
    sid       = "AlertingServicesPublishToEncryptedSns"
    effect    = "Allow"
    resources = ["*"]
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_kms_key" "this" {
  count = var.enable_kms_cmk ? 1 : 0

  description             = "Shared CMK for Bitwarden backups, secrets, alerts and audit logs"
  key_usage               = "ENCRYPT_DECRYPT"
  enable_key_rotation     = true
  rotation_period_in_days = 365
  deletion_window_in_days = var.deletion_window_in_days
  multi_region            = false
  policy                  = data.aws_iam_policy_document.key.json
}

resource "aws_kms_alias" "this" {
  count = var.enable_kms_cmk ? 1 : 0

  name          = "alias/${var.key_alias}"
  target_key_id = aws_kms_key.this[0].key_id
}

# EBS volumes use the AWS-managed aws/ebs key so instance launches do not need
# key administrators to hold kms:CreateGrant and Decrypt on the shared CMK.
resource "aws_ebs_encryption_by_default" "this" {
  count = var.enable_ebs_default_encryption ? 1 : 0

  enabled = true
}

# Encrypted versioned S3 bucket for daily Bitwarden Lite vault archives.
# No Object Lock in Compliance mode so the temporary student account can be cleaned up after the course.
# No Glacier/Cold Storage transitions to avoid 90-day minimum storage and 128 KB object fees (lecture 2).
# In Learner Lab mode, an AWS Academy SCP denies s3:GetBucketObjectLockConfiguration, so the bare bucket
# is created through a single-resource CloudFormation stack while Terraform manages all security settings.

# Public access block, versioning, lifecycle, and encryption are configured below via local.backup_bucket_id.
# trivy:ignore:AVD-AWS-0086
# trivy:ignore:AVD-AWS-0087
# trivy:ignore:AVD-AWS-0089
# trivy:ignore:AVD-AWS-0090
# trivy:ignore:AVD-AWS-0091
# trivy:ignore:AVD-AWS-0093
# trivy:ignore:AVD-AWS-0094
# trivy:ignore:AVD-AWS-0132
resource "aws_s3_bucket" "backups" {
  #checkov:skip=CKV_AWS_18:Server access logging would require another S3 bucket; CloudTrail records management calls on this bucket.
  #checkov:skip=CKV_AWS_144:Cross-region replication is out of scope for the 50 USD course budget.
  #checkov:skip=CKV_AWS_145:Encryption is configured in aws_s3_bucket_server_side_encryption_configuration.backups via local.backup_bucket_id (CMK when enabled).
  #checkov:skip=CKV_AWS_21:Versioning is configured in aws_s3_bucket_versioning.backups via local.backup_bucket_id.
  #checkov:skip=CKV2_AWS_6:Public access block is configured in aws_s3_bucket_public_access_block.backups via local.backup_bucket_id.
  #checkov:skip=CKV2_AWS_61:Lifecycle expiration is configured in aws_s3_bucket_lifecycle_configuration.backups via local.backup_bucket_id.
  #checkov:skip=CKV2_AWS_62:No S3 event notification consumers are required for backup uploads.
  count = var.create_bucket_with_cloudformation ? 0 : 1

  bucket        = local.backup_bucket_name
  force_destroy = true

  tags = {
    Name = local.backup_bucket_name
  }
}

resource "aws_cloudformation_stack" "backup_bucket" {
  #checkov:skip=CKV_AWS_124:One-resource helper stack managed by Terraform to work around Learner Lab s3:GetBucketObjectLockConfiguration SCP.
  count = var.create_bucket_with_cloudformation ? 1 : 0

  name = "${var.name_prefix}-backup-bucket"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Bare S3 bucket for Bitwarden backups; all security settings are managed by Terraform"
    Resources = {
      Bucket = {
        Type           = "AWS::S3::Bucket"
        DeletionPolicy = "Delete"
        Properties     = { BucketName = local.backup_bucket_name }
      }
    }
    Outputs = {
      BucketName = { Value = { Ref = "Bucket" } }
      BucketArn  = { Value = { "Fn::GetAtt" = ["Bucket", "Arn"] } }
    }
  })
}

locals {
  backup_bucket_id  = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.backup_bucket[0].outputs["BucketName"] : aws_s3_bucket.backups[0].id
  backup_bucket_arn = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.backup_bucket[0].outputs["BucketArn"] : aws_s3_bucket.backups[0].arn
}

resource "aws_s3_bucket_public_access_block" "backups" {
  bucket = local.backup_bucket_id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "backups" {
  bucket = local.backup_bucket_id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "backups" {
  bucket = local.backup_bucket_id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backups" {
  #checkov:skip=CKV2_AWS_67:Key rotation is enabled on the shared CMK in infra/modules/kms; AWS-managed keys rotate automatically.
  bucket = local.backup_bucket_id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.use_cmk ? "aws:kms" : "AES256"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = local.use_cmk
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = local.backup_bucket_id

  rule {
    id     = "expire-bitwarden-backups-no-glacier"
    status = "Enabled"

    filter {}

    expiration {
      days = var.backup_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = var.backup_noncurrent_retention_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.backups]
}

# Resource policy aligned with lectures 5 and 12 and Security Engineer requirements:
# - Deny all non-TLS (HTTP) requests.
# - Prevent encryption algorithm downgrade on PutObject (and require the shared CMK when enabled).
# - Deny DeleteObject, DeleteObjectVersion, and DeleteBucket against ransomware and compromised hosts.
#   S3 Lifecycle expiration still operates natively because it is performed by S3 itself.
data "aws_iam_policy_document" "backups" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.backup_bucket_arn, "${local.backup_bucket_arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "DenyWrongEncryptionAlgorithm"
    effect    = "Deny"
    actions   = ["s3:PutObject"]
    resources = ["${local.backup_bucket_arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEqualsIfExists"
      variable = "s3:x-amz-server-side-encryption"
      values   = [local.use_cmk ? "aws:kms" : "AES256"]
    }
  }

  dynamic "statement" {
    for_each = local.use_cmk ? [1] : []

    content {
      sid       = "DenyWrongKmsKeyOnUpload"
      effect    = "Deny"
      actions   = ["s3:PutObject"]
      resources = ["${local.backup_bucket_arn}/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }

      condition {
        test     = "StringNotEqualsIfExists"
        variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
        values   = [var.kms_key_arn]
      }
    }
  }

  statement {
    sid       = "DenyBackupDeletion"
    effect    = "Deny"
    actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion", "s3:DeleteBucket"]
    resources = [local.backup_bucket_arn, "${local.backup_bucket_arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

resource "aws_s3_bucket_policy" "backups" {
  bucket = local.backup_bucket_id
  policy = data.aws_iam_policy_document.backups.json

  depends_on = [aws_s3_bucket_public_access_block.backups]
}

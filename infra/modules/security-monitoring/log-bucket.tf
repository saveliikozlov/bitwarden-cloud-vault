# Central bucket for CloudTrail and AWS Config delivery.
# No Object Lock: this is a temporary student account that must be cleaned up after the course.
#
# The Learner Lab SCP denies s3:GetBucketObjectLockConfiguration, which aws_s3_bucket reads on
# every refresh. In that mode the bare bucket is created by a minimal CloudFormation stack and
# every other setting (encryption, versioning, policy, public access block) stays in Terraform.
resource "aws_s3_bucket" "logs" {
  #checkov:skip=CKV_AWS_18:Server access logging of the log bucket itself would need a second bucket; CloudTrail already records management API calls on it.
  #checkov:skip=CKV_AWS_144:Cross-region replication is out of scope for the 50 USD budget.
  #checkov:skip=CKV2_AWS_62:No consumers for S3 event notifications on audit logs.
  #checkov:skip=CKV2_AWS_61:Lifecycle is configured in aws_s3_bucket_lifecycle_configuration.logs (referenced through local.log_bucket_id).
  #checkov:skip=CKV2_AWS_6:Public access block is configured in aws_s3_bucket_public_access_block.logs.
  #checkov:skip=CKV_AWS_145:Encryption is configured in aws_s3_bucket_server_side_encryption_configuration.logs (CMK when enabled).
  #checkov:skip=CKV_AWS_21:Versioning is configured in aws_s3_bucket_versioning.logs.
  count = var.create_bucket_with_cloudformation ? 0 : 1

  bucket = local.log_bucket_name

  # Lets terraform destroy empty the bucket during course cleanup. The deny-delete bucket policy
  # below is removed first in the destroy order, so day-to-day deletion is still blocked.
  force_destroy = true
}

resource "aws_cloudformation_stack" "log_bucket" {
  #checkov:skip=CKV_AWS_124:One-resource helper stack managed by Terraform; changes are visible in CloudTrail and Terraform plans.
  count = var.create_bucket_with_cloudformation ? 1 : 0

  name = "${var.name_prefix}-security-log-bucket"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Bare S3 bucket for security logs; all settings are managed by Terraform"
    Resources = {
      Bucket = {
        Type           = "AWS::S3::Bucket"
        DeletionPolicy = "Delete"
        Properties     = { BucketName = local.log_bucket_name }
      }
    }
    Outputs = {
      BucketName = { Value = { Ref = "Bucket" } }
      BucketArn  = { Value = { "Fn::GetAtt" = ["Bucket", "Arn"] } }
    }
  })
}

locals {
  log_bucket_id  = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.log_bucket[0].outputs["BucketName"] : aws_s3_bucket.logs[0].id
  log_bucket_arn = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.log_bucket[0].outputs["BucketArn"] : aws_s3_bucket.logs[0].arn
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = local.log_bucket_id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  bucket = local.log_bucket_id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = local.log_bucket_id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  #checkov:skip=CKV2_AWS_67:Key rotation is enabled on the CMK in the kms module; AWS-managed keys rotate automatically.
  bucket = local.log_bucket_id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.use_cmk ? "aws:kms" : "AES256"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = local.use_cmk
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = local.log_bucket_id

  rule {
    id     = "expire-audit-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.log_expiration_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.logs]
}

data "aws_iam_policy_document" "logs_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.log_bucket_arn, "${local.log_bucket_arn}/*"]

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
    sid    = "DenyLogTampering"
    effect = "Deny"
    # Lifecycle expiration still works: it is performed by S3 itself, not by a principal.
    actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion", "s3:DeleteBucket"]
    resources = [local.log_bucket_arn, "${local.log_bucket_arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }

  statement {
    sid       = "CloudTrailAclCheck"
    effect    = "Allow"
    actions   = ["s3:GetBucketAcl"]
    resources = [local.log_bucket_arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "CloudTrailWrite"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${local.log_bucket_arn}/${local.cloudtrail_prefix}/AWSLogs/${local.account_id}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }

  statement {
    sid       = "ConfigAclCheckAndList"
    effect    = "Allow"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [local.log_bucket_arn]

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

  statement {
    sid       = "ConfigWrite"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${local.log_bucket_arn}/${local.config_prefix}/AWSLogs/${local.account_id}/Config/*"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket = local.log_bucket_id
  policy = data.aws_iam_policy_document.logs_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.logs]
}

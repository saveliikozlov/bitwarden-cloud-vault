# S3 bucket for Application Load Balancer access logs.
# AWS ALB log delivery requires SSE-S3 (AES256); SSE-KMS is not supported for ALB access logs.
# In Learner Lab mode, an AWS Academy SCP denies s3:GetBucketObjectLockConfiguration, so the bare bucket
# is created through a single-resource CloudFormation stack while Terraform manages all bucket settings.

# Public access block, versioning, lifecycle, and SSE-S3 encryption are configured below via local.alb_logs_bucket_id.
# trivy:ignore:AVD-AWS-0086
# trivy:ignore:AVD-AWS-0087
# trivy:ignore:AVD-AWS-0089
# trivy:ignore:AVD-AWS-0090
# trivy:ignore:AVD-AWS-0091
# trivy:ignore:AVD-AWS-0093
# trivy:ignore:AVD-AWS-0094
# trivy:ignore:AVD-AWS-0132
resource "aws_s3_bucket" "alb_logs" {
  #checkov:skip=CKV_AWS_18:Server access logging of the ALB log bucket itself would require another bucket; CloudTrail records management events on it.
  #checkov:skip=CKV_AWS_144:Cross-region replication is out of scope for the 50 USD course budget.
  #checkov:skip=CKV_AWS_145:AWS ALB access log delivery requires SSE-S3 (AES256) and rejects SSE-KMS.
  #checkov:skip=CKV_AWS_21:Versioning is configured in aws_s3_bucket_versioning.alb_logs via local.alb_logs_bucket_id.
  #checkov:skip=CKV2_AWS_6:Public access block is configured in aws_s3_bucket_public_access_block.alb_logs via local.alb_logs_bucket_id.
  #checkov:skip=CKV2_AWS_61:Lifecycle expiration is configured in aws_s3_bucket_lifecycle_configuration.alb_logs via local.alb_logs_bucket_id.
  #checkov:skip=CKV2_AWS_62:No S3 event notification consumers are needed for ALB access logs.
  count = var.create_bucket_with_cloudformation ? 0 : 1

  bucket        = local.alb_logs_bucket_name
  force_destroy = true

  tags = {
    Name = local.alb_logs_bucket_name
  }
}

resource "aws_cloudformation_stack" "alb_logs_bucket" {
  #checkov:skip=CKV_AWS_124:One-resource helper stack managed by Terraform to work around Learner Lab s3:GetBucketObjectLockConfiguration SCP.
  count = var.create_bucket_with_cloudformation ? 1 : 0

  name = "${var.name_prefix}-alb-logs-bucket"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Bare S3 bucket for ALB access logs; all security settings are managed by Terraform"
    Resources = {
      Bucket = {
        Type           = "AWS::S3::Bucket"
        DeletionPolicy = "Delete"
        Properties     = { BucketName = local.alb_logs_bucket_name }
      }
    }
    Outputs = {
      BucketName = { Value = { Ref = "Bucket" } }
      BucketArn  = { Value = { "Fn::GetAtt" = ["Bucket", "Arn"] } }
    }
  })
}

locals {
  alb_logs_bucket_id  = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.alb_logs_bucket[0].outputs["BucketName"] : aws_s3_bucket.alb_logs[0].id
  alb_logs_bucket_arn = var.create_bucket_with_cloudformation ? aws_cloudformation_stack.alb_logs_bucket[0].outputs["BucketArn"] : aws_s3_bucket.alb_logs[0].arn
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  bucket = local.alb_logs_bucket_id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "alb_logs" {
  bucket = local.alb_logs_bucket_id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "alb_logs" {
  bucket = local.alb_logs_bucket_id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  #checkov:skip=CKV2_AWS_67:AWS ALB access log delivery requires SSE-S3 (AES256); KMS CMK is unsupported by ELB log delivery.
  bucket = local.alb_logs_bucket_id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = local.alb_logs_bucket_id

  rule {
    id     = "expire-alb-access-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.alb_log_expiration_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 14
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.alb_logs]
}

data "aws_iam_policy_document" "alb_logs" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.alb_logs_bucket_arn, "${local.alb_logs_bucket_arn}/*"]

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
    sid       = "AllowRegionalElbAccountLogDelivery"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${local.alb_logs_bucket_arn}/${local.alb_logs_prefix}/AWSLogs/${local.account_id}/*"]

    principals {
      type        = "AWS"
      identifiers = [data.aws_elb_service_account.this.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "alb_logs" {
  bucket = local.alb_logs_bucket_id
  policy = data.aws_iam_policy_document.alb_logs.json

  depends_on = [aws_s3_bucket_public_access_block.alb_logs]
}

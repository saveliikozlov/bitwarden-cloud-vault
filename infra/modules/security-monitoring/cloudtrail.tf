# Exactly one multi-region trail for management events (the first copy is free).
resource "aws_cloudtrail" "this" {
  #checkov:skip=CKV2_AWS_10:Management events reach EventBridge natively; CloudWatch Logs delivery would need a new IAM role, which Learner Lab blocks, and adds ingestion cost.
  #checkov:skip=CKV_AWS_252:Alerting is done by EventBridge rules on individual API calls, not by per-file SNS notifications.
  #checkov:skip=CKV_AWS_35:Log files are encrypted with the shared CMK when enable_kms_cmk is true; Learner Lab fallback uses SSE-S3 bucket encryption.
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.logs.id
  s3_key_prefix                 = local.cloudtrail_prefix
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  kms_key_id                    = var.kms_key_arn

  event_selector {
    read_write_type           = "All"
    include_management_events = true
  }

  depends_on = [aws_s3_bucket_policy.logs]
}

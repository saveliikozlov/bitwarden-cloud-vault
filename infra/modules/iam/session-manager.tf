# Session Manager preferences (lecture 11): shells run as the OS user from the caller's
# SSMSessionRunAs tag (bwops / bwdev) instead of the privileged ssm-user, and every session
# is logged to CloudWatch Logs.
resource "aws_cloudwatch_log_group" "ssm_sessions" {
  #checkov:skip=CKV_AWS_158:Encrypted with the AWS-managed CloudWatch Logs key; the CMK is reserved for vault data and alerts.
  #checkov:skip=CKV_AWS_338:Retention follows the 14-day project budget policy.
  count = local.n

  name              = "${trimsuffix(var.log_group_prefix, "/")}/ssm-sessions"
  retention_in_days = 14
}

resource "aws_ssm_document" "session_preferences" {
  count = local.n

  name            = "SSM-SessionManagerRunShell"
  document_type   = "Session"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "1.0"
    description   = "Bitwarden Session Manager preferences: Run As and session logging"
    sessionType   = "Standard_Stream"
    inputs = {
      runAsEnabled                = true
      runAsDefaultUser            = "bwreadonly"
      cloudWatchLogGroupName      = aws_cloudwatch_log_group.ssm_sessions[0].name
      cloudWatchEncryptionEnabled = false
      cloudWatchStreamingEnabled  = true
      idleSessionTimeout          = "20"
      maxSessionDuration          = "60"
      shellProfile = {
        linux = "exec /bin/bash"
      }
    }
  })
}

# ---------------------------------------------------------------- Bitwarden EC2 instance role
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "ec2" {
  statement {
    sid       = "WriteBackupsNoDelete"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:AbortMultipartUpload"]
    resources = ["${local.backup_bucket_arn}/*"]
  }

  statement {
    sid       = "ListBackupBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [local.backup_bucket_arn]
  }

  statement {
    sid       = "ReadOwnSecrets"
    effect    = "Allow"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = [local.secrets_arn]
  }

  statement {
    sid       = "UseSharedKeyThroughServices"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [local.kms_keys_arn]

    condition {
      test     = "ForAnyValue:StringEquals"
      variable = "kms:ResourceAliases"
      values   = ["alias/${var.kms_key_alias}"]
    }

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.${local.region}.amazonaws.com", "ssm.${local.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "WriteBitwardenLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = [local.log_groups_arn, "${local.log_groups_arn}:*"]
  }

  statement {
    sid       = "PublishBitwardenMetrics"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["Bitwarden", "CWAgent"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  count = local.n

  name               = "BitwardenEc2Role"
  description        = "Bitwarden host: SSM agent, write-only backups, read own secrets, write logs"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_policy" "ec2" {
  count = local.n

  name        = "BitwardenEc2Policy"
  description = "Least-privilege data access for the Bitwarden host"
  policy      = data.aws_iam_policy_document.ec2.json
}

resource "aws_iam_role_policy_attachment" "ec2" {
  for_each = var.enable_iam_management ? {
    app = aws_iam_policy.ec2[0].arn
    ssm = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
  } : {}

  role       = aws_iam_role.ec2[0].name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "ec2" {
  count = local.n

  name = "BitwardenEc2Role"
  role = aws_iam_role.ec2[0].name
}

# ---------------------------------------------------------------- Auto-remediation Lambda role
data "aws_iam_policy_document" "lambda_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

data "aws_iam_policy_document" "remediation" {
  #checkov:skip=CKV_AWS_111:Writes are limited to revoking SG rules and turning S3 Block Public Access back on; both only reduce exposure.
  #checkov:skip=CKV_AWS_356:ec2:DescribeSecurityGroups has no resource-level permissions.
  statement {
    sid       = "InspectSecurityGroups"
    effect    = "Allow"
    actions   = ["ec2:DescribeSecurityGroups"]
    resources = ["*"]
  }

  statement {
    sid       = "RevokeSecurityGroupRules"
    effect    = "Allow"
    actions   = ["ec2:RevokeSecurityGroupIngress"]
    resources = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:security-group/*"]
  }

  statement {
    sid       = "RestoreS3BlockPublicAccess"
    effect    = "Allow"
    actions   = ["s3:GetBucketPublicAccessBlock", "s3:PutBucketPublicAccessBlock"]
    resources = ["arn:${local.partition}:s3:::*"]
  }

  statement {
    sid       = "PublishSecurityAlerts"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [local.alerts_topic_arn]
  }

  statement {
    sid       = "EncryptAlertMessages"
    effect    = "Allow"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [local.kms_keys_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["sns.${local.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "WriteOwnLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:/aws/lambda/${var.name_prefix}-security-autoremediation:*"]
  }
}

resource "aws_iam_role" "remediation" {
  count = local.n

  name               = "BitwardenRemediationRole"
  description        = "Auto-remediation Lambda: revoke open admin ports, restore S3 Block Public Access"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_policy" "remediation" {
  count = local.n

  name        = "BitwardenRemediationPolicy"
  description = "Only the actions the auto-remediation Lambda needs"
  policy      = data.aws_iam_policy_document.remediation.json
}

resource "aws_iam_role_policy_attachment" "remediation" {
  count = local.n

  role       = aws_iam_role.remediation[0].name
  policy_arn = aws_iam_policy.remediation[0].arn
}

# ---------------------------------------------------------------- AWS Backup service role
# Dedicated Bitwarden* role so the GitHub apply role can pass it (iam:PassRole is limited to Bitwarden*).
# A fresh account has no AWSBackupDefaultServiceRole until someone opens AWS Backup in the console.
data "aws_iam_policy_document" "backup_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "backup" {
  count = local.n

  name               = "BitwardenBackupRole"
  description        = "AWS Backup service role for daily EBS snapshots of the Bitwarden host"
  assume_role_policy = data.aws_iam_policy_document.backup_trust.json
}

# Backup only: restores are a manual Ops action, so the restore policy is not attached by default.
resource "aws_iam_role_policy_attachment" "backup" {
  count = local.n

  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

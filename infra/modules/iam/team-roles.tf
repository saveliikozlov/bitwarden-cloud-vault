# Three short-lived STS roles for the team. Nobody gets permissions on their IAM user directly:
# users sit in a group whose only right is to assume the matching role with MFA (lecture 4).

data "aws_iam_policy_document" "assume_with_mfa" {
  statement {
    sid     = "AccountUsersWithMfa"
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "AWS"
      identifiers = [local.account_root_arn]
    }

    dynamic "condition" {
      for_each = local.mfa_conditions

      content {
        test     = condition.value.test
        variable = condition.value.variable
        values   = condition.value.values
      }
    }
  }
}

# Explicit denies shared by all human roles: Session Manager documents that bypass command logging.
data "aws_iam_policy_document" "session_manager_guardrails" {
  statement {
    sid     = "DenySsmDocumentsThatBypassCommandLogging"
    effect  = "Deny"
    actions = ["ssm:StartSession"]
    resources = [
      "arn:${local.partition}:ssm:*:*:document/AWS-StartSSHSession",
      "arn:${local.partition}:ssm:*:*:document/AWS-StartPortForwardingSession",
      "arn:${local.partition}:ssm:*:*:document/AWS-StartPortForwardingSessionToRemoteHost",
    ]
  }
}

resource "aws_iam_policy" "session_manager_guardrails" {
  count = local.n

  name        = "BitwardenSessionManagerGuardrails"
  description = "Denies SSH and port-forwarding Session Manager documents, which bypass session command logging"
  policy      = data.aws_iam_policy_document.session_manager_guardrails.json
}

# ---------------------------------------------------------------- Ops and Support
data "aws_iam_policy_document" "ops" {
  #checkov:skip=CKV_AWS_356:Describe/List/Get actions in ReadInfrastructure do not support resource-level scoping; mutating actions are tag- or ARN-scoped.
  #checkov:skip=CKV_AWS_111:Writes are limited to instances tagged application=bitwarden and to backup jobs.
  #checkov:skip=CKV_AWS_108:Ops reads backups only from the backup bucket, needed for documented restore tests.
  statement {
    sid    = "ReadInfrastructure"
    effect = "Allow"
    actions = [
      "ec2:Describe*",
      "elasticloadbalancing:Describe*",
      "cloudwatch:Describe*",
      "cloudwatch:Get*",
      "cloudwatch:List*",
      "logs:Describe*",
      "logs:Get*",
      "logs:FilterLogEvents",
      "logs:StartQuery",
      "logs:GetQueryResults",
      "backup:Describe*",
      "backup:List*",
      "budgets:ViewBudget",
      "ce:Get*",
      "ssm:Describe*",
      "ssm:List*",
      "ssm:GetCommandInvocation",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "OperateOnlyBitwardenInstances"
    effect    = "Allow"
    actions   = ["ec2:StartInstances", "ec2:StopInstances", "ec2:RebootInstances", "ec2:CreateSnapshot", "ec2:CreateTags"]
    resources = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:*/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/application"
      values   = ["bitwarden"]
    }
  }

  statement {
    sid       = "SessionManagerToBitwardenInstances"
    effect    = "Allow"
    actions   = ["ssm:StartSession"]
    resources = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:instance/*"]

    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/application"
      values   = ["bitwarden"]
    }
  }

  statement {
    sid     = "SessionManagerShellDocumentAndOwnSessions"
    effect  = "Allow"
    actions = ["ssm:StartSession", "ssm:TerminateSession", "ssm:ResumeSession"]
    resources = [
      "arn:${local.partition}:ssm:${local.region}::document/SSM-SessionManagerRunShell",
      "arn:${local.partition}:ssm:*:${local.account_id}:session/$${aws:userid}-*",
    ]
  }

  statement {
    sid       = "StartBackupAndRestoreJobs"
    effect    = "Allow"
    actions   = ["backup:StartBackupJob", "backup:StartRestoreJob"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadBackupsForRestoreTests"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetObject"]
    resources = [local.backup_bucket_arn, "${local.backup_bucket_arn}/*"]
  }
}

resource "aws_iam_policy" "ops" {
  count = local.n

  name        = "BitwardenOpsPolicy"
  description = "Day-to-day operations of the Bitwarden host, backups and budgets"
  policy      = data.aws_iam_policy_document.ops.json
}

resource "aws_iam_role" "ops" {
  count = local.n

  name                 = "BitwardenOpsRole"
  description          = "Ops and Support: operate the Bitwarden host, backups, patching and budgets"
  assume_role_policy   = data.aws_iam_policy_document.assume_with_mfa.json
  max_session_duration = var.role_max_session_seconds

  # Session Manager Run As: shells open as this unprivileged OS user instead of ssm-user (lecture 11).
  tags = { SSMSessionRunAs = "bwops" }
}

resource "aws_iam_role_policy_attachment" "ops" {
  for_each = var.enable_iam_management ? {
    ops        = aws_iam_policy.ops[0].arn
    guardrails = aws_iam_policy.session_manager_guardrails[0].arn
  } : {}

  role       = aws_iam_role.ops[0].name
  policy_arn = each.value
}

# ---------------------------------------------------------------- App Developer
data "aws_iam_policy_document" "dev" {
  #checkov:skip=CKV_AWS_356:Remaining "*" actions are Describe/GetQueryResults calls without resource-level support.
  statement {
    sid    = "ReadApplicationTelemetry"
    effect = "Allow"
    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "cloudwatch:GetMetricData",
      "cloudwatch:ListMetrics",
      "logs:DescribeLogGroups",
      "logs:GetQueryResults",
      "ssm:DescribeInstanceInformation",
      "ssm:DescribeSessions",
    ]
    resources = ["*"]
  }

  # Application logs only: host auth logs (/bitwarden/os-auth), VPC Flow Logs and Session Manager
  # transcripts (/bitwarden/ssm-sessions) stay with the Ops and Security roles.
  statement {
    sid       = "ReadOnlyApplicationLogGroups"
    effect    = "Allow"
    actions   = ["logs:DescribeLogStreams", "logs:GetLogEvents", "logs:FilterLogEvents", "logs:StartQuery"]
    resources = flatten([for arn in local.dev_log_group_arns : [arn, "${arn}:*"]])
  }

  statement {
    sid       = "SessionManagerToBitwardenInstances"
    effect    = "Allow"
    actions   = ["ssm:StartSession"]
    resources = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:instance/*"]

    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/application"
      values   = ["bitwarden"]
    }
  }

  statement {
    sid     = "SessionManagerShellDocumentAndOwnSessions"
    effect  = "Allow"
    actions = ["ssm:StartSession", "ssm:TerminateSession", "ssm:ResumeSession"]
    resources = [
      "arn:${local.partition}:ssm:${local.region}::document/SSM-SessionManagerRunShell",
      "arn:${local.partition}:ssm:*:${local.account_id}:session/$${aws:userid}-*",
    ]
  }
}

resource "aws_iam_policy" "dev" {
  count = local.n

  name        = "BitwardenDevPolicy"
  description = "Application developer: logs, metrics and Session Manager shell on the Bitwarden host"
  policy      = data.aws_iam_policy_document.dev.json
}

resource "aws_iam_role" "dev" {
  count = local.n

  name                 = "BitwardenDevRole"
  description          = "App Developer: troubleshoot the Bitwarden containers, no access to secrets or backups"
  assume_role_policy   = data.aws_iam_policy_document.assume_with_mfa.json
  max_session_duration = var.role_max_session_seconds
  permissions_boundary = aws_iam_policy.dev_boundary[0].arn

  tags = { SSMSessionRunAs = "bwdev" }
}

resource "aws_iam_role_policy_attachment" "dev" {
  for_each = var.enable_iam_management ? {
    dev        = aws_iam_policy.dev[0].arn
    guardrails = aws_iam_policy.session_manager_guardrails[0].arn
  } : {}

  role       = aws_iam_role.dev[0].name
  policy_arn = each.value
}

# ---------------------------------------------------------------- Security Engineer
data "aws_iam_policy_document" "security" {
  #checkov:skip=CKV_AWS_109:This is the security administrator role; IAM writes are limited to Bitwarden* roles and policies.
  #checkov:skip=CKV_AWS_111:Security service administration is the purpose of the role; data access is explicitly denied below.
  #checkov:skip=CKV_AWS_356:Security services (CloudTrail, Config, GuardDuty) are account-wide; KMS rights are further limited by the key policy.
  statement {
    sid    = "ManageSecurityServices"
    effect = "Allow"
    actions = [
      "cloudtrail:*",
      "config:*",
      "guardduty:*",
      "securityhub:*",
      "access-analyzer:*",
      "events:*",
      "sns:Get*",
      "sns:List*",
      "sns:Publish",
      "logs:Describe*",
      "logs:Get*",
      "logs:FilterLogEvents",
      "logs:StartQuery",
      "logs:GetQueryResults",
      "iam:Get*",
      "iam:List*",
      "iam:GenerateCredentialReport",
      "iam:GenerateServiceLastAccessedDetails",
      "iam:SimulatePrincipalPolicy",
      "ec2:Describe*",
      "s3:GetBucket*",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:ListAllMyBuckets",
      "s3:ListBucket",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageBitwardenIamPolicies"
    effect = "Allow"
    actions = [
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
      "iam:SetDefaultPolicyVersion",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
    ]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:policy/Bitwarden*",
      "arn:${local.partition}:iam::${local.account_id}:role/Bitwarden*",
    ]
  }

  statement {
    sid    = "KmsKeyAdministrationOnly"
    effect = "Allow"
    actions = [
      "kms:Create*", "kms:Describe*", "kms:Enable*", "kms:List*", "kms:Put*", "kms:Update*",
      "kms:Revoke*", "kms:Disable*", "kms:Get*", "kms:TagResource", "kms:UntagResource",
      "kms:ScheduleKeyDeletion", "kms:CancelKeyDeletion", "kms:RotateKeyOnDemand",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "ReadAuditLogBucket"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["arn:${local.partition}:s3:::${var.name_prefix}-security-logs-${local.account_id}/*"]
  }

  # Separation of duties (lectures 5 and 12): Security governs the key and the telemetry,
  # but can never read vault backups or application secrets.
  statement {
    sid       = "DenyDecryptExceptCloudTrailLogs"
    effect    = "Deny"
    actions   = ["kms:Decrypt", "kms:ReEncryptFrom"]
    resources = ["*"]

    condition {
      test     = "Null"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["true"]
    }
  }

  # Write-only secret seeding: Security stores new SecureString values (the key policy allows
  # Encrypt via SSM for key administrators) but the Deny statements below stop any read-back.
  statement {
    sid       = "SeedApplicationSecretsWriteOnly"
    effect    = "Allow"
    actions   = ["ssm:PutParameter", "ssm:AddTagsToResource"]
    resources = [local.secrets_arn]
  }

  statement {
    sid       = "ListParameterMetadata"
    effect    = "Allow"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]
  }

  statement {
    sid       = "EncryptSecretsViaSsm"
    effect    = "Allow"
    actions   = ["kms:Encrypt", "kms:GenerateDataKey"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${local.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "DenyApplicationSecretsAndBackups"
    effect    = "Deny"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParameterHistory", "secretsmanager:GetSecretValue", "s3:GetObject"]
    resources = [local.secrets_arn, "${local.backup_bucket_arn}/*", "arn:${local.partition}:secretsmanager:*:${local.account_id}:secret:*"]
  }

  # GetParametersByPath is authorized against the requested path only, so a recursive read of
  # /bitwarden would bypass the prefix-scoped deny above.
  statement {
    sid       = "DenyRecursiveParameterReads"
    effect    = "Deny"
    actions   = ["ssm:GetParametersByPath"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "security" {
  count = local.n

  name        = "BitwardenSecurityPolicy"
  description = "Security Engineer: IAM, KMS key administration, CloudTrail, Config, GuardDuty; no access to vault data"
  policy      = data.aws_iam_policy_document.security.json
}

resource "aws_iam_role" "security" {
  count = local.n

  name                 = "BitwardenSecurityRole"
  description          = "Security Engineer: governs IAM, KMS lifecycle and security telemetry, cannot decrypt vault data"
  assume_role_policy   = data.aws_iam_policy_document.assume_with_mfa.json
  max_session_duration = var.role_max_session_seconds
}

resource "aws_iam_role_policy_attachment" "security" {
  count = local.n

  role       = aws_iam_role.security[0].name
  policy_arn = aws_iam_policy.security[0].arn
}

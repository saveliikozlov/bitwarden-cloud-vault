# Scoped AWS Config: one region, a handful of resource types and six managed rules,
# instead of recording everything (which is what makes Config expensive).
locals {
  config_role_arn = coalesce(
    var.config_role_arn,
    "arn:${local.partition}:iam::${local.account_id}:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig",
  )

  config_rules = {
    encrypted-volumes = {
      identifier = "ENCRYPTED_VOLUMES"
      params     = null
      scope      = ["AWS::EC2::Volume"]
      periodic   = false
    }
    s3-bucket-public-read-prohibited = {
      identifier = "S3_BUCKET_PUBLIC_READ_PROHIBITED"
      params     = null
      scope      = ["AWS::S3::Bucket"]
      periodic   = false
    }
    restricted-common-ports = {
      identifier = "RESTRICTED_INCOMING_TRAFFIC"
      params = {
        blockedPort1 = "22"
        blockedPort2 = "3389"
        blockedPort3 = "3306"
        blockedPort4 = "5432"
        blockedPort5 = "1433"
      }
      scope    = ["AWS::EC2::SecurityGroup"]
      periodic = false
    }
    cloud-trail-enabled = {
      identifier = "CLOUD_TRAIL_ENABLED"
      params     = null
      scope      = null
      periodic   = true
    }
    iam-password-policy = {
      identifier = "IAM_PASSWORD_POLICY"
      params = {
        RequireUppercaseCharacters = "true"
        RequireLowercaseCharacters = "true"
        RequireSymbols             = "true"
        RequireNumbers             = "true"
        MinimumPasswordLength      = "14"
        PasswordReusePrevention    = "24"
        MaxPasswordAge             = "90"
      }
      scope    = null
      periodic = true
    }
    required-tags = {
      identifier = "REQUIRED_TAGS"
      params     = { for index, key in var.required_tag_keys : "tag${index + 1}Key" => key }
      scope      = ["AWS::EC2::Instance", "AWS::EC2::Volume", "AWS::EC2::SecurityGroup", "AWS::S3::Bucket"]
      periodic   = false
    }
  }
}

# Config cannot assume LabRole (its trust policy has no config.amazonaws.com), so the
# AWS-managed service-linked role is used. Creating it is allowed even in Learner Lab.
resource "aws_iam_service_linked_role" "config" {
  count = var.enable_aws_config && var.config_role_arn == null ? 1 : 0

  aws_service_name = "config.amazonaws.com"

  # Learner Lab denies iam:TagRole; tags on a service-linked role carry no cost-allocation value anyway.
  lifecycle {
    ignore_changes = [tags, tags_all]
  }
}

resource "aws_config_configuration_recorder" "this" {
  #checkov:skip=CKV2_AWS_48:Recording is deliberately scoped to the resource types our rules evaluate, to keep Config within budget.
  count = var.enable_aws_config ? 1 : 0

  name     = "${var.name_prefix}-recorder"
  role_arn = local.config_role_arn

  recording_group {
    all_supported                 = false
    include_global_resource_types = false
    resource_types = [
      "AWS::EC2::Instance",
      "AWS::EC2::Volume",
      "AWS::EC2::SecurityGroup",
      "AWS::S3::Bucket",
      "AWS::CloudTrail::Trail",
      "AWS::KMS::Key",
    ]

    recording_strategy {
      use_only = "INCLUSION_BY_RESOURCE_TYPES"
    }
  }

  recording_mode {
    recording_frequency = "CONTINUOUS"
  }
}

resource "aws_config_delivery_channel" "this" {
  count = var.enable_aws_config ? 1 : 0

  name           = "${var.name_prefix}-delivery"
  s3_bucket_name = local.log_bucket_id
  s3_key_prefix  = local.config_prefix
  s3_kms_key_arn = var.kms_key_arn

  snapshot_delivery_properties {
    delivery_frequency = "TwentyFour_Hours"
  }

  depends_on = [aws_config_configuration_recorder.this, aws_s3_bucket_policy.logs, aws_iam_service_linked_role.config]
}

resource "aws_config_configuration_recorder_status" "this" {
  #checkov:skip=CKV2_AWS_45:The recorder is enabled; it records a scoped resource list on purpose (see CKV2_AWS_48).
  count = var.enable_aws_config ? 1 : 0

  name       = aws_config_configuration_recorder.this[0].name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

resource "aws_config_config_rule" "this" {
  for_each = { for name, rule in local.config_rules : name => rule if var.enable_aws_config }

  name             = each.key
  input_parameters = each.value.params == null ? null : jsonencode(each.value.params)

  maximum_execution_frequency = each.value.periodic ? "TwentyFour_Hours" : null

  source {
    owner             = "AWS"
    source_identifier = each.value.identifier
  }

  dynamic "scope" {
    for_each = each.value.scope == null ? [] : [each.value.scope]

    content {
      compliance_resource_types = scope.value
    }
  }

  depends_on = [aws_config_configuration_recorder.this]
}

# Groups carry only managed policies (no inline policies, no policies on users - lecture 4).
locals {
  groups = {
    ops      = { name = "BitwardenOps", role = "BitwardenOpsRole" }
    dev      = { name = "BitwardenDevs", role = "BitwardenDevRole" }
    security = { name = "BitwardenSecurity", role = "BitwardenSecurityRole" }
  }
}

resource "aws_iam_group" "team" {
  for_each = var.enable_iam_management ? local.groups : {}

  name = each.value.name
}

data "aws_iam_policy_document" "assume_team_role" {
  for_each = local.groups

  statement {
    sid       = "AssumeOwnTeamRoleWithMfa"
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/${each.value.role}"]

    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

resource "aws_iam_policy" "assume_team_role" {
  for_each = var.enable_iam_management ? local.groups : {}

  name        = "${each.value.name}AssumeRole"
  description = "Lets members of ${each.value.name} assume ${each.value.role} with MFA"
  policy      = data.aws_iam_policy_document.assume_team_role[each.key].json
}

resource "aws_iam_group_policy_attachment" "assume_team_role" {
  for_each = var.enable_iam_management ? local.groups : {}

  group      = aws_iam_group.team[each.key].name
  policy_arn = aws_iam_policy.assume_team_role[each.key].arn
}

# Users may manage only their own password and MFA device; everything else needs MFA first.
data "aws_iam_policy_document" "self_service_mfa" {
  statement {
    sid    = "ManageOwnCredentials"
    effect = "Allow"
    actions = [
      "iam:GetUser",
      "iam:ChangePassword",
      "iam:GetLoginProfile",
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:ResyncMFADevice",
      "iam:ListMFADevices",
      "iam:ListVirtualMFADevices",
    ]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:user/$${aws:username}",
      "arn:${local.partition}:iam::${local.account_id}:mfa/*",
    ]
  }

  statement {
    sid    = "DenyEverythingElseWithoutMfa"
    effect = "Deny"
    not_actions = [
      "iam:GetUser",
      "iam:ChangePassword",
      "iam:GetLoginProfile",
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:ResyncMFADevice",
      "iam:ListMFADevices",
      "iam:ListVirtualMFADevices",
      "sts:GetSessionToken",
    ]
    resources = ["*"]

    condition {
      test     = "BoolIfExists"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["false"]
    }
  }
}

resource "aws_iam_policy" "self_service_mfa" {
  count = local.n

  name        = "BitwardenSelfServiceMfa"
  description = "Users manage their own password and MFA; all other actions require MFA"
  policy      = data.aws_iam_policy_document.self_service_mfa.json
}

resource "aws_iam_group_policy_attachment" "self_service_mfa" {
  for_each = var.enable_iam_management ? local.groups : {}

  group      = aws_iam_group.team[each.key].name
  policy_arn = aws_iam_policy.self_service_mfa[0].arn
}

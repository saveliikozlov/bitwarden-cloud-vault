#!/usr/bin/env bash
# Store Bitwarden application secrets in SSM Parameter Store as SecureString.
#
# Run as BitwardenSecurityRole (write-only: it can encrypt via SSM but never read back) or, in
# AWS Academy Learner Lab, as the voclabs session. Use AWS CloudShell, Linux or macOS.
# Values are read without echo and handed to the AWS CLI through a 0600 temp file, so they never
# appear in shell history, process arguments or Terraform state.
#
# Usage:
#   security/scripts/seed-secrets.sh [key-id] [name ...]
#   key-id  KMS key for SecureString; default alias/bitwarden-prod. Use
#           "$(terraform -chdir=infra output -raw security_ssm_kms_key_id)" to pick the right one
#           (alias/aws/ssm in AWS-managed mode).
#   name    Subset of parameters to (re)write, for example to rotate the SMTP password only.
set -euo pipefail
set +x

REGION="${AWS_REGION:-us-east-1}"
PREFIX="/bitwarden/secrets"
KEY_ID="${1:-alias/bitwarden-prod}"
shift || true

# Names consumed by app/scripts/load-secrets.sh.
ALL_NAMES=(installation-id installation-key smtp-email smtp-host smtp-username smtp-password)
if [ "$#" -gt 0 ]; then
  NAMES=("$@")
else
  NAMES=("${ALL_NAMES[@]}")
fi

for name in "${NAMES[@]}"; do
  if [[ ! " ${ALL_NAMES[*]} " == *" $name "* ]]; then
    echo "Unknown parameter name: $name (expected one of: ${ALL_NAMES[*]})" >&2
    exit 2
  fi
done

umask 077
TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT

for name in "${NAMES[@]}"; do
  read -r -s -p "Value for $PREFIX/$name: " value
  echo

  # Same restrictions as app/scripts/load-secrets.sh, which writes the values into a quoted .env file.
  case "$value" in
    "" | None | *\'* | *\\* | *$'\n'* | *$'\r'*)
      echo "Rejected $name: value is empty or contains a quote, backslash or line break." >&2
      exit 1
      ;;
  esac

  printf '%s' "$value" > "$TMP_FILE"
  unset value

  version="$(aws ssm put-parameter \
    --name "$PREFIX/$name" \
    --type SecureString \
    --key-id "$KEY_ID" \
    --tier Standard \
    --overwrite \
    --value "file://$TMP_FILE" \
    --region "$REGION" \
    --query Version --output text --no-cli-pager)"

  : > "$TMP_FILE"
  echo "Stored $PREFIX/$name (version $version)"
done

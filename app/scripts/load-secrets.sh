#!/bin/bash
set -euo pipefail
set +x

# Load application secrets from AWS SSM Parameter Store.
# https://docs.aws.amazon.com/cli/latest/reference/ssm/get-parameter.html
# https://github.com/bitwarden/self-host/blob/main/bitwarden-lite/settings.env

APP_DIR="/opt/bitwarden"
SSM_PREFIX="/bitwarden/secrets"
REGION="${AWS_REGION:-us-east-1}"

DOMAIN="${1:?Bitwarden domain is required}"
REAL_IPS="${2:?Public subnet CIDRs are required}"

if [[ "$EUID" -ne 0 ]]; then
    echo "This script must be run as root!"
    exit 1
fi

get_parameter() {
    aws ssm get-parameter \
        --name "$SSM_PREFIX/$1" \
        --with-decryption \
        --output text \
        --query "Parameter.Value" \
        --region "$REGION" \
        --no-cli-pager
}

# Write a value safely to the environment file
write_value() {
    local value="$2"

    case "$value" in
        ""|None|*\'*|*\\*|*$'\n'*|*$'\r'*)
            echo "Invalid or unsupported value for $1" >&2
            return 1
            ;;
    esac

    printf "%s='%s'\n" "$1" "$value"
}

# Protect the environment file
umask 077
TEMP_FILE=$(mktemp "$APP_DIR/.env.XXXXXX")
trap 'rm -f "$TEMP_FILE"' EXIT

{
    write_value BW_DOMAIN "$DOMAIN"
    write_value BW_REAL_IPS "$REAL_IPS"

    echo "BW_DB_PROVIDER=sqlite"
    echo "BW_PORT_HTTP=8080"
    echo "BW_ENABLE_SSL=false"

    INSTALLATION_ID=$(get_parameter installation-id)
    INSTALLATION_KEY=$(get_parameter installation-key)

    write_value BW_INSTALLATION_ID "$INSTALLATION_ID"
    write_value BW_INSTALLATION_KEY "$INSTALLATION_KEY"

    SMTP_EMAIL=$(get_parameter smtp-email)
    SMTP_HOST=$(get_parameter smtp-host)
    SMTP_USERNAME=$(get_parameter smtp-username)
    SMTP_PASSWORD=$(get_parameter smtp-password)

    write_value globalSettings__mail__replyToEmail "$SMTP_EMAIL"
    write_value globalSettings__mail__smtp__host "$SMTP_HOST"
    write_value globalSettings__mail__smtp__username "$SMTP_USERNAME"
    write_value globalSettings__mail__smtp__password "$SMTP_PASSWORD"

    echo "globalSettings__mail__smtp__port=587"
    echo "globalSettings__mail__smtp__ssl=false"
    echo "globalSettings__mail__smtp__startTls=true"

} > "$TEMP_FILE"

chmod 600 "$TEMP_FILE"
mv -f "$TEMP_FILE" "$APP_DIR/.env"

echo "Environment file created successfully!"
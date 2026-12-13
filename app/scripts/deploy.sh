#!/bin/bash
set -euo pipefail

APP_DIR="/opt/bitwarden"

DOMAIN="${1:?Bitwarden domain is required}"
REAL_IPS="${2:?Public subnet CIDRs are required}"

# Check permissions
if [[ "$EUID" -ne 0 ]]; then
    echo "This script must be run as root."
    exit 1
fi

# Check if EC2 is ready
if [[ ! -f /var/lib/bitwarden-bootstrap-complete ]]; then
    echo "EC2 setup is not complete."
    exit 1
fi

cd "$APP_DIR"

# Load secrets
bash scripts/load-secrets.sh "$DOMAIN" "$REAL_IPS"

# Validate Docker Compose
docker compose config --quiet

# Download and start Bitwarden
docker compose pull
docker compose up -d

# Check container status
docker compose ps

# Check application health
curl --fail --silent --show-error \
    --retry 12 --retry-connrefused --retry-all-errors \
    --retry-delay 5 --max-time 5 \
    http://127.0.0.1:8080/alive > /dev/null

echo "Bitwarden deployment completed successfully."
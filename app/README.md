# Bitwarden Application

## 1. Overview

This directory contains the configuration and scripts for running Bitwarden Lite on AWS EC2 using Docker Compose and SQLite.

## 2. Files

| File | Description |
| --- | --- |
| `docker-compose.yml` | Bitwarden container configuration. |
| `.env.example` | Environment variables template without secrets. |
| `.gitignore` | Excludes local logs and backups from Git. |
| `scripts/load-secrets.sh` | Loads secrets from AWS SSM Parameter Store. |
| `scripts/deploy.sh` | Starts Bitwarden and checks its status. |

## 3. Requirements

- EC2 instance with Docker and Docker Compose.
- AWS CLI.
- Access to AWS SSM Parameter Store.
- Bitwarden installation ID and installation key.
- SMTP account.
- Configured domain and HTTPS.

## 4. SSM Parameters

The deployment script expects the following parameters:

| Parameter | Description |
| --- | --- |
| `/bitwarden/secrets/installation-id` | Bitwarden installation ID |
| `/bitwarden/secrets/installation-key` | Bitwarden installation key |
| `/bitwarden/secrets/smtp-email` | Sender email |
| `/bitwarden/secrets/smtp-host` | SMTP server |
| `/bitwarden/secrets/smtp-username` | SMTP username |
| `/bitwarden/secrets/smtp-password` | SMTP password |

Secrets must never be committed to Git.

## 5. Deployment

Copy the application files to `/opt/bitwarden/` on the EC2 instance.
Run the deployment script as root using AWS SSM Run Command.

```bash
cd /opt/bitwarden
bash scripts/deploy.sh "<domain>" "<public-subnet-cidrs>"
```

Replace the arguments with the actual domain and public subnet CIDRs.
The public subnet CIDRs must be comma-separated, for example `10.10.1.0/24,10.10.2.0/24` for the default VPC configuration.
The script loads secrets, creates the `.env` file, starts the container, and checks the application status.

## 6. Container Management

Check the container status:

```bash
docker compose ps
```

View container logs:

```bash
docker compose logs --tail=100
```

Restart the container:

```bash
docker compose restart
```

## 7. Access and Permissions

- Files in `/opt/bitwarden/` are owned by root.
- The deployment script must be run as root.
- The `bwops` user manages the Bitwarden container using `sudo /usr/local/sbin/bitwarden-ops`.
- Access to application secrets is restricted.

## 8. References

- [Bitwarden Lite Deployment](https://bitwarden.com/help/install-and-deploy-lite/)
- [Docker Compose Documentation](https://docs.docker.com/compose/)
- [AWS SSM Parameter Store](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html)
- [Container Update Guide](../docs/runbooks/container-update-guide.md)

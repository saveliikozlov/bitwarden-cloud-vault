# Container Update Guide

## 1. Purpose

This guide describes how to safely update the Bitwarden Docker container without losing application data.  
AWS SSM Patch Manager updates the operating system but does not update Docker images.

## 2. Before Updating

- Inform team members about possible downtime.
- Check the current Bitwarden version.
- Read the release notes for the new version.
- Ask Ops/Support to create and verify a fresh backup.
- Make sure the previous version and configuration are available.

## 3. Security Scan

Use Trivy to check the new Docker image for vulnerabilities.

```bash
trivy image --scanners vuln --severity HIGH,CRITICAL --exit-code 1 ghcr.io/bitwarden/lite:<version>
```

The Trivy image scan must be performed locally or in the CI pipeline, not on the EC2 instance.  
Replace `<version>` with the selected Bitwarden version.   
Do not continue if the security scan fails. Review the results with the Security Engineer.

## 4. Container Update

Update the image version in `docker-compose.yml`.   
Always use a fixed image version instead of the `latest` tag.  
The Bitwarden Lite image should be pinned by both version tag and SHA-256 digest to ensure reproducible deployments.   
After the changes are reviewed and approved, use AWS Systems Manager Run Command to run the update on the EC2 instance.

The following commands must be executed as root via AWS Systems Manager Run Command.  
The `bwops` user is not a member of the Docker group and manages the container using `sudo /usr/local/sbin/bitwarden-ops`.

```bash
cd /opt/bitwarden

docker compose pull
docker compose up -d
docker compose ps
```

The existing application data must be preserved.

## 5. Verification

After the update, check that:

- The Bitwarden container is running.
- The application is available through HTTPS.
- Users can log in using MFA.
- Existing passwords and collections are available.
- Collection permissions work correctly.
- The browser extension works.
- Email delivery works.
- Application logs are available in CloudWatch.

## 6. Rollback

If the update fails:

1. Inform Ops/Support and the Security Engineer.
2. Check the application logs.
3. Check if the previous version is compatible with the updated database.
4. Return to the previous image version if it is safe.
5. Restore the backup with Ops/Support if needed.
6. Repeat the verification steps.

## 7. Update Record

Record the following information after each update:

- Update date.
- Previous version.
- New version.
- Trivy scan results.
- Verification results.
- Responsible team member.

## 8. References

- [Bitwarden Lite Deployment](https://bitwarden.com/help/install-and-deploy-lite/)
- [Trivy Documentation](https://trivy.dev/docs/)
- [AWS SSM Run Command](https://docs.aws.amazon.com/systems-manager/latest/userguide/run-command.html)
- [Bitwarden Backup Documentation](https://bitwarden.com/help/backup-on-premise/)

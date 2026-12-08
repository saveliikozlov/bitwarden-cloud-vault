# Self-hosted Bitwarden in AWS

Group project for the SEC312 Cloud Infrastructure and Security course at Kyiv School of Economics.

The team deploys an official self-hosted Bitwarden password manager in AWS using Terraform for Infrastructure as Code. The architecture focuses on least-privilege IAM, network segmentation, encryption at rest and in transit, centralized monitoring, automated patching, and strict cost control within a 50 USD total project budget.

## Team roles

| Member | Role | Main scope |
| --- | --- | --- |
| Savelii Kozlov | Ops and Support, Team Lead | Terraform baseline, VPC networking, backups, disaster recovery, FinOps budgets, SSM patching, team coordination |
| Hanna Halka | App Developer | Official Bitwarden deployment, TLS and SMTP setup, container configuration, structured logs, CI validation |
| Alina Myshkovska | Security Engineer | IAM roles and boundaries, KMS encryption, CloudTrail, AWS Config, GuardDuty, incident response, threat model |

## Project scope

The MVP includes these components:

- Official self-hosted Bitwarden running on a single AWS EC2 instance inside a private subnet
- HTTPS with automated TLS certificates, configured SMTP delivery, and restricted network access
- One Bitwarden organization, three test users, two collections, collection access control, and MFA
- Verification through the web interface and browser extension using synthetic passwords only
- Automated backups, a documented restore test, and verification of user access revocation

## Git workflow

Direct pushes to `main` are blocked. Every change goes through a feature branch and a pull request:

1. Create a short-lived branch from `main` using the format `feat/<topic>`, `fix/<topic>`, `infra/<topic>`, or `docs/<topic>`.
2. Keep commits focused and follow Conventional Commits.
3. Open a pull request against `main` and fill out the pull request template.
4. Obtain at least one peer approval from another team member before merging.
5. Never commit AWS credentials, `.env` files, `.tfvars` files with real values, private keys, or Terraform state files.

## Planned repository layout

- `infra/` holds Terraform modules and environment configurations.
- `app/` holds Bitwarden deployment configuration and non-secret templates.
- `security/` holds IAM matrices, threat model, compliance mappings, and incident runbooks.
- `docs/` holds the architecture diagram, architecture specification, requirements, FinOps report, and presentation notes.
- `.github/` holds pull request templates, code ownership rules, and CI workflows.

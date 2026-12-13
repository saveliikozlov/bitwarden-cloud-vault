# Application Architecture

## 1. Overview

This project will deploy an official self-hosted Bitwarden password manager on AWS.  
Bitwarden allows users to store and share passwords, manage access to collections, and use two-factor authentication.  
The project is designed for a small educational environment with a total budget of $50.  
This document describes the planned application architecture.

## 2. Architecture Diagram

![Application Architecture](app-architecture.drawio.jpeg)

Users connect to Bitwarden through a web browser or browser extension. The Application Load Balancer sends requests to Bitwarden running on an EC2 instance in a private subnet.  
Outbound internet access from the private subnet is provided by an EC2-based NAT instance running fck-nat.

## 3. Technology Stack

| Component | Technology |
| --- | --- |
| Application | Bitwarden Lite |
| Container image | ghcr.io/bitwarden/lite |
| Container management | Docker Compose |
| Operating system | Amazon Linux 2023 |
| Compute | AWS EC2 t3.small |
| Database | SQLite |
| Storage | AWS EBS |
| Secret management | AWS SSM Parameter Store |
| Logging | Amazon CloudWatch Logs |
| Email delivery | External SMTP relay |
| CI/CD | GitHub Actions |

## 4. Application Components

### 4.1 Container and Database

Bitwarden Lite will run in a single Docker container with a fixed image version.  
SQLite is used for the MVP because it is simple and does not require a separate database server.  
Application data will be stored on an encrypted EBS volume in `/opt/bitwarden/bwdata/`.  
The data must not be lost after container restarts or updates.

### 4.2 HTTPS and SMTP

Users connect to the application using HTTPS on port 443.  
The Application Load Balancer handles TLS and sends HTTP requests to Bitwarden on port 8080.  
An external SMTP relay uses port 587 with STARTTLS to send verification emails and organization invitations.

### 4.3 Secret Management

Bitwarden installation credentials and SMTP credentials will be stored in AWS SSM Parameter Store as SecureString parameters.  
Passwords, tokens, and other secrets must not be stored in Git.

## 5. Expected Workload

| Metric | Expected value |
| --- | --- |
| Organizations | 1 |
| Test users | 3 |
| Organization members | 2 (Owner and User) |
| Users outside the organization | 1 |
| Collections | 2 |
| Concurrent users | Up to 3 |
| Average request rate | Less than 1 request/second |
| Peak request rate | Up to 10 requests/second |
| Vault items | 10–30 |
| Estimated data size | Less than 100 MB |

These numbers are estimates and must be checked during testing.  
A single EC2 instance with SQLite is expected to be enough for this small project.

## 6. Security and Logging

The application must support:

- HTTPS.
- Two-factor authentication using TOTP.
- Access control for collections.
- User access revocation.

Only synthetic test passwords will be used.  
Application and reverse proxy logs will be sent to CloudWatch Logs using CloudWatch Agent.  
Bitwarden logs are stored using the `/opt/bitwarden/logs:/var/log/bitwarden` volume mount.  
JSON logs should help detect failed login attempts and HTTP errors.  
The free Bitwarden organization supports two members and two collections. The third test user remains outside the organization to verify access isolation.

## 7. References

- [Bitwarden Lite Deployment](https://bitwarden.com/help/install-and-deploy-lite/)
- [Bitwarden Database Options](https://bitwarden.com/help/database-options/)
- [AWS EC2 T3 Instances](https://aws.amazon.com/ec2/instance-types/t3/)

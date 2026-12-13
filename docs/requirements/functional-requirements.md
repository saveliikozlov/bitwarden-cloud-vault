# Functional Requirements

## 1. Purpose

The purpose of this project is to provide a secure password manager for a small team.  
Users should be able to store passwords, share them with other team members, and manage access to shared collections.

**Functional Requirements (FR)** – What should the system do? (e.g. store passwords)  
**Non-Functional Requirements (NFR)** – How should the system work? (e.g. use HTTPS)  
**User Stories (US)** – What does the user want to do and why? (e.g. store passwords so they do not need to remember them)

## 2. Requirements and User Stories

| ID | Requirement/User Story |
| --- | --- |
| FR-1 | Users can create an account and log in. |
| NFR-1 | External connections must use HTTPS. |
| US-1 | As a user, I want to store my passwords securely so that I do not need to remember every password. |
| FR-2 | Users can store passwords and secure notes. |
| NFR-2 | Application secrets must not be stored in Git. |
| US-2 | As a team member, I want to access shared passwords so that I can work with my team. |
| FR-3 | The system supports three test users. Two users are members of the organization, and the third user is outside the organization. |
| NFR-3 | Only synthetic test passwords can be used. |
| US-3 | As an organization owner, I want to manage collection permissions so that users can only access allowed passwords. |
| FR-4 | The organization contains two collections within the free license limits. |
| NFR-4 | Application data must survive container restarts. |
| US-4 | As a user, I want to use two-factor authentication so that my account is more secure. |
| FR-5 | The organization owner can manage access to collections. |
| NFR-5 | Application logs must be sent to CloudWatch Logs. |
| US-5 | As a user, I want to use the browser extension so that I can easily access my passwords. |
| FR-6 | Organization members can access only allowed collections. Users outside the organization cannot access shared collections. |
| NFR-6 | Application data must be backed up and recoverable. |
| US-6 | As an organization owner, I want to remove a user's access so that former team members cannot receive shared passwords from the organization. |
| FR-7 | Users can enable two-factor authentication using TOTP. |
| NFR-7 | The project must stay within the $50 budget. |
| US-7 | As a user, I want to receive email invitations so that I can join the organization. |
| FR-8 | Users can access their vault through a web browser. |
| NFR-8 | All three test users must enable two-factor authentication. |
| FR-9 | Users can access their vault through the official Bitwarden browser extension. |
| FR-10 | The system sends verification emails and organization invitations. |
| FR-11 | The organization owner can remove a user's access to shared collections. |

## 3. Acceptance Criteria

The MVP is complete when:

- Bitwarden is available through HTTPS.
- One organization with two members and two collections is configured.
- Three test accounts are created: one Owner, one User, and one user outside the organization.
- The user outside the organization cannot access shared collections.
- Collection permissions work correctly.
- All test users have TOTP enabled.
- Email verification and invitations work.
- The web vault and browser extension work correctly.
- User access revocation is successfully tested.
- Application logs are available in CloudWatch.
- Application data can be restored from a backup.

All requirements must be tested before the final demonstration.
# Defense presentation guide and speaker notes

Deck file: [bitwarden-cloud-vault-defense.pptx](bitwarden-cloud-vault-defense.pptx) (13 slides, 16:9 widescreen, designed for Google Slides).

## 1. Importing into Google Slides

1. Upload `docs/presentation/bitwarden-cloud-vault-defense.pptx` to Google Drive.
2. Right-click the file and select **Open with -> Google Slides**, then choose **File -> Save as Google Slides** so all three team members can edit simultaneously.
3. Google Slides natively loads the embedded Google Fonts (`Space Grotesk`, `DM Sans`, and `IBM Plex Mono`) without font substitution.
4. Open **Presenter view** during the defense to read the built-in speaker notes and timings attached to every slide.

## 2. Five screenshots to insert before the 18:00 defense

Every remaining slot is marked with a dashed frame inside the slides so screenshots can be dropped in cleanly without re-laying out the deck:

| Slide | Slot | What to capture | Owner |
| --- | --- | --- | --- |
| Slide 8 | Auto-remediation & SNS alert | Lambda CloudWatch log stream `/aws/lambda/bitwarden-prod-security-autoremediation` or SNS email confirming TCP 22 revocation | Alina / Savelii |
| Slide 9 | CloudWatch Dashboard | `bitwarden-prod-ops-dashboard` showing EC2 CPU, memory, root disk, and ALB widgets | Savelii |
| Slide 10 | S3 backup & restore proof | S3 objects `.tar.gz` and `.sha256` in `bitwarden-prod-backups-923705039655` plus Bitwarden login after clean restore and measured RTO | Savelii & Hanna |
| Slide 11 | Actual Learner Lab spend | Replace `[INSERT ACTUAL]` with the Learner Lab budget counter reading before defense (for example `$2.15 / $50.00`) | Savelii |
| Slide 13 | Bitwarden Web Vault & Browser Extension | Live `https://vault.sgoat.me` showing organization collections + TOTP MFA, and official browser extension autofill + User 2 revocation | Hanna |

## 3. 20-minute presenter timing

| Time | Slides | Presenter | Focus |
| --- | --- | --- | --- |
| 00:00 - 06:00 | Slides 1 to 4 | Savelii | Scope, $50 constraint, AWS infrastructure architecture, defense-in-depth networking, live TLS 1.3 proof |
| 06:00 - 08:00 | Slide 5 | Hanna | Bitwarden Lite container contract, atomic SSM secret loading, GitHub Actions CI pipeline |
| 08:00 - 13:00 | Slides 6 to 8 | Alina | IAM/RBAC matrix, KMS Separation of Duties, zero-secret pipeline, GDPR crypto-shredding, 6-second auto-remediation |
| 13:00 - 16:45 | Slides 9 to 11 | Savelii (with Alina on GuardDuty/Config) | Live Config & GuardDuty, CloudWatch Dashboard, SSM Patch Manager (`87/0`), two-tier backup & restore, FinOps chart |
| 16:45 - 18:15 | Slide 12 | Alina | Transparent Learner Lab boundaries, NIST/CIS/GDPR mapping, 6-account AWS SRA scaling & 4 SCPs |
| 18:15 - 20:00+ | Slide 13 + Live Browser | Hanna & Team | Live 5-step demo on `https://vault.sgoat.me` + AWS Console proof + Q&A |

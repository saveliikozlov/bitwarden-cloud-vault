variable "name_prefix" {
  description = "Naming prefix for compute resources, for example bitwarden-prod."
  type        = string

  validation {
    condition     = length(var.name_prefix) <= 28
    error_message = "name_prefix must be 28 characters or fewer so ALB and Target Group names stay within AWS 32-character limits."
  }
}

variable "vpc_id" {
  description = "VPC ID where the Bitwarden EC2 instance and Application Load Balancer run."
  type        = string
}

variable "public_subnet_ids" {
  description = "Two public subnet IDs across Availability Zones for the Application Load Balancer."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) == 2
    error_message = "Exactly two public subnets in separate Availability Zones are required for the ALB."
  }
}

variable "private_subnet_id" {
  description = "Private application subnet ID for the Bitwarden Unified EC2 instance."
  type        = string
}

variable "alb_security_group_id" {
  description = "Security Group ID attached to the Application Load Balancer."
  type        = string
}

variable "bitwarden_security_group_id" {
  description = "Security Group ID attached to the Bitwarden Unified EC2 instance."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type for official Bitwarden Unified."
  type        = string
  default     = "t3.small"
}

variable "ebs_volume_size_gb" {
  description = "Encrypted gp3 root EBS volume size in GiB for the Bitwarden host."
  type        = number
  default     = 20

  validation {
    condition     = var.ebs_volume_size_gb >= 20 && var.ebs_volume_size_gb <= 50
    error_message = "ebs_volume_size_gb must stay between 20 and 50 GiB for FinOps control."
  }
}

variable "ami_id" {
  description = "Optional AMI ID override for the Bitwarden host. Null selects the latest standard Amazon Linux 2023 AMI."
  type        = string
  default     = null
}

variable "instance_profile_name" {
  description = "IAM instance profile attached to the Bitwarden EC2 host: LabInstanceProfile in Learner Lab or BitwardenEc2Role in standard AWS."
  type        = string
}

variable "app_port" {
  description = "HTTP container port on which Bitwarden Unified listens behind the Application Load Balancer."
  type        = number
  default     = 8080

  validation {
    condition     = var.app_port >= 1024 && var.app_port <= 65535
    error_message = "app_port must be an unprivileged TCP port between 1024 and 65535."
  }
}

variable "health_check_path" {
  description = "Unauthenticated HTTP health check path for Bitwarden Unified."
  type        = string
  default     = "/alive"
}

variable "domain_name" {
  description = "Public DNS name for the Bitwarden HTTPS endpoint and ACM certificate."
  type        = string
}

variable "create_acm_certificate" {
  description = "Request a DNS-validated public ACM certificate when acm_certificate_arn is not supplied."
  type        = bool
  default     = true
}

variable "acm_certificate_arn" {
  description = "Optional pre-validated ACM certificate ARN. When set, no new ACM certificate is requested."
  type        = string
  default     = null
}

variable "enable_alb" {
  description = "Provision the Application Load Balancer, target group, and listeners. Set false between work sessions to avoid ongoing ALB and IPv4 charges while preserving EC2 data and ACM certificate."
  type        = bool
  default     = true
}

variable "enable_https_listener" {
  description = "Wait for ACM DNS validation and attach the HTTPS 443 listener when enable_alb is true. Set false only during initial bootstrap before adding the external DNS validation CNAME."
  type        = bool
  default     = true
}

variable "alb_ssl_policy" {
  description = "TLS security policy for the ALB HTTPS listener."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "create_bucket_with_cloudformation" {
  description = "Create the bare ALB access logs S3 bucket via CloudFormation. Required in Learner Lab where an SCP denies s3:GetBucketObjectLockConfiguration."
  type        = bool
  default     = false
}

variable "alb_log_expiration_days" {
  description = "Days after which ALB access log objects expire from S3."
  type        = number
  default     = 30

  validation {
    condition     = var.alb_log_expiration_days >= 7 && var.alb_log_expiration_days <= 90
    error_message = "alb_log_expiration_days must stay between 7 and 90 days."
  }
}

variable "docker_compose_version" {
  description = "Pinned Docker Compose CLI plugin release installed on Amazon Linux 2023 (v2.40.3 includes the CVE-2025-62725 fix)."
  type        = string
  default     = "v2.40.3"
}

variable "docker_compose_sha256" {
  description = "Pinned SHA-256 checksums for the Docker Compose CLI plugin binaries by uname architecture."
  type        = map(string)
  default = {
    x86_64  = "dba9d98e1ba5bfe11d88c99b9bd32fc4a0624a30fafe68eea34d61a3e42fd372"
    aarch64 = "d26373b19e89160546d15407516cc59f453030d9bc5b43ba7faf16f7b4980137"
  }
}

variable "bitwarden_uid" {
  description = "Numeric UID that owns Bitwarden Lite data, logs, and local backup staging directories (911 matches ghcr.io/bitwarden/lite)."
  type        = number
  default     = 911
}

variable "bitwarden_gid" {
  description = "Numeric GID that owns Bitwarden Lite data, logs, and local backup staging directories (911 matches ghcr.io/bitwarden/lite)."
  type        = number
  default     = 911
}

variable "stateful_tags" {
  description = "Additional tags applied to stateful compute resources such as Backup = true."
  type        = map(string)
  default = {
    Backup = "true"
  }
}

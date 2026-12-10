variable "aws_region" {
  description = "AWS region for all project resources. Restricted to us-east-1 and us-west-2 to match AWS Academy Learner Lab and the DenyUnsupportedRegions SCP."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "Region must be us-east-1 or us-west-2."
  }
}

variable "project_name" {
  description = "Application name used in resource naming and the mandatory application tag."
  type        = string
  default     = "bitwarden"
}

variable "environment" {
  description = "Deployment environment used in resource naming and the mandatory environment tag."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "stage", "prod"], var.environment)
    error_message = "Environment must be dev, stage, or prod."
  }
}

variable "owner_tag" {
  description = "Team or owner identifier for the mandatory owner cost allocation tag."
  type        = string
  default     = "sec312-team2"
}

variable "cost_center" {
  description = "Cost center identifier for the mandatory costcenter cost allocation tag."
  type        = string
  default     = "sec312-bitwarden"
}

variable "vpc_cidr" {
  description = "Primary IPv4 CIDR block for the custom VPC."
  type        = string
  default     = "10.10.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zones" {
  description = "Two Availability Zones used for public and private subnets."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "Exactly two Availability Zones are required."
  }
}

variable "allowed_cidrs" {
  description = "IPv4 CIDR blocks permitted to reach the Application Load Balancer over HTTPS on port 443 and HTTP on port 80. Port 80 is used only for a 301 redirect to HTTPS."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.allowed_cidrs : can(cidrnetmask(cidr))])
    error_message = "Every entry in allowed_cidrs must be a valid IPv4 CIDR block."
  }
}

variable "bitwarden_domain" {
  description = "Public domain name for the Bitwarden HTTPS endpoint and ACM certificate."
  type        = string
  default     = "vault.example.com"
}

variable "bitwarden_instance_type" {
  description = "EC2 instance type for official Bitwarden Unified."
  type        = string
  default     = "t3.small"
}

variable "bitwarden_ebs_volume_size_gb" {
  description = "Encrypted gp3 root EBS volume size in GiB for the Bitwarden host."
  type        = number
  default     = 20

  validation {
    condition     = var.bitwarden_ebs_volume_size_gb >= 20 && var.bitwarden_ebs_volume_size_gb <= 50
    error_message = "bitwarden_ebs_volume_size_gb must stay between 20 and 50 GiB for FinOps control."
  }
}

variable "nat_instance_type" {
  description = "Compact EC2 instance type for the NAT instance replacing managed NAT Gateway."
  type        = string
  default     = "t4g.nano"
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days to avoid unbounded storage costs."
  type        = number
  default     = 14

  validation {
    condition     = contains([7, 14, 30], var.log_retention_days)
    error_message = "log_retention_days must be 7, 14, or 30."
  }
}

variable "monthly_budget_limit_usd" {
  description = "Hard project budget ceiling in USD."
  type        = number
  default     = 50

  validation {
    condition     = var.monthly_budget_limit_usd > 0 && var.monthly_budget_limit_usd <= 50
    error_message = "monthly_budget_limit_usd must not exceed the 50 USD course ceiling."
  }
}

variable "alert_email" {
  description = "Email address for SNS security, operations, and budget notifications."
  type        = string
  default     = ""
}

variable "use_learner_lab" {
  description = "Enable AWS Academy Learner Lab compatibility mode using pre-created LabRole and LabInstanceProfile."
  type        = bool
  default     = true
}

variable "lab_role_name" {
  description = "Pre-created IAM role name in AWS Academy Learner Lab."
  type        = string
  default     = "LabRole"
}

variable "lab_instance_profile_name" {
  description = "Pre-created EC2 instance profile name in AWS Academy Learner Lab."
  type        = string
  default     = "LabInstanceProfile"
}

variable "enable_iam_management" {
  description = "Create custom IAM roles, groups, permission boundaries, and GitHub OIDC provider. Set false in Learner Lab."
  type        = bool
  default     = false
}

variable "enable_kms_cmk" {
  description = "Create a dedicated Customer Managed KMS Key. Set false when Learner Lab restricts kms:CreateKey."
  type        = bool
  default     = false
}

variable "enable_aws_config" {
  description = "Enable scoped AWS Config recorder and managed compliance rules."
  type        = bool
  default     = false
}

variable "enable_guardduty" {
  description = "Enable Amazon GuardDuty core detector within the 30-day free trial."
  type        = bool
  default     = false
}

variable "enable_budgets" {
  description = "Create AWS Budgets ceiling and 50 and 90 percent alert notifications."
  type        = bool
  default     = false
}

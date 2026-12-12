variable "name_prefix" {
  description = "Naming prefix for all network resources, for example bitwarden-prod."
  type        = string
}

variable "vpc_cidr" {
  description = "Primary IPv4 CIDR block for the custom VPC."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zones" {
  description = "Two Availability Zones used for public and private subnets."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "Exactly two Availability Zones are required."
  }
}

variable "allowed_cidrs" {
  description = "IPv4 CIDR blocks permitted to reach the Application Load Balancer on TCP 443 and TCP 80."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.allowed_cidrs : can(cidrnetmask(cidr))])
    error_message = "Every entry in allowed_cidrs must be a valid IPv4 CIDR block."
  }

  validation {
    condition     = length(var.allowed_cidrs) <= 5
    error_message = "allowed_cidrs supports at most 5 entries to stay within the default 20-rule AWS Network ACL quota."
  }
}

variable "bitwarden_app_port" {
  description = "TCP port on which the Bitwarden Unified container receives traffic from the Application Load Balancer."
  type        = number
  default     = 8080

  validation {
    condition     = var.bitwarden_app_port >= 1024 && var.bitwarden_app_port <= 65535
    error_message = "bitwarden_app_port must be an unprivileged TCP port between 1024 and 65535."
  }
}

variable "nat_instance_type" {
  description = "EC2 instance type for the fck-nat NAT instance."
  type        = string
  default     = "t4g.nano"
}

variable "nat_ami_id" {
  description = "Optional AMI ID override for the NAT instance. Null selects the latest official fck-nat AL2023 AMI."
  type        = string
  default     = null
}

variable "nat_instance_profile_name" {
  description = "Optional IAM instance profile for SSM Session Manager access to the NAT instance."
  type        = string
  default     = null
}

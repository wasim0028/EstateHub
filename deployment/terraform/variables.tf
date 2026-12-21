# ── Identity ─────────────────────────────────────────────────

variable "project_name" {
  description = "Prefix for every resource. Lowercase, hyphens only."
  type        = string
  default     = "estatehub"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project_name))
    error_message = "project_name must be 2-21 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "dev, staging or prod. prod turns on Multi-AZ, deletion protection and a final snapshot."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging or prod."
  }
}

variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "github_repository" {
  description = "owner/repo that GitHub Actions is allowed to deploy from."
  type        = string
}

# ── Network ──────────────────────────────────────────────────

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "az_count" {
  type    = number
  default = 2
}

variable "single_nat_gateway" {
  description = "One NAT gateway (~$32/mo) instead of one per AZ. Cheaper, but an AZ outage takes outbound traffic down."
  type        = bool
  default     = true
}

# ── EKS ──────────────────────────────────────────────────────

variable "kubernetes_version" {
  description = "Check `aws eks describe-cluster-versions` for what is in standard support; versions in extended support cost 6x more per hour."
  type        = string
  default     = "1.34"
}

variable "eks_public_access_cidrs" {
  description = "Who can reach the Kubernetes API from the internet. Restrict to your office/home IP once you can."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "admin_principal_arns" {
  description = "IAM users/roles that get cluster-admin (for kubectl). Do not list the identity that runs apply."
  type        = list(string)
  default     = []
}

# ── Database ─────────────────────────────────────────────────

variable "db_name" {
  type    = string
  default = "estatehub"
}

variable "db_username" {
  type    = string
  default = "estatehub"
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.small"
}

variable "db_allocated_storage" {
  type    = number
  default = 20
}

variable "db_max_allocated_storage" {
  type    = number
  default = 100
}

variable "db_multi_az" {
  description = "null follows the environment: on for prod, off otherwise."
  type        = bool
  default     = null
}

variable "db_backup_retention_days" {
  type    = number
  default = 7
}

# ── Edge ─────────────────────────────────────────────────────

variable "domain_name" {
  description = "Public hostname, e.g. estatehub.example.com. Empty = use the ALB's generated DNS name over HTTP."
  type        = string
  default     = ""
}

variable "acm_certificate_arn" {
  description = "ACM certificate in this region for domain_name. Required for HTTPS."
  type        = string
  default     = ""
}

# ── Optional ─────────────────────────────────────────────────

variable "enable_prometheus" {
  description = "Create an Amazon Managed Prometheus workspace and its IAM role."
  type        = bool
  default     = false
}

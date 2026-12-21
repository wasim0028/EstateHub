# Non-secret settings. Nothing here is a credential.

project_name = "estatehub"
environment  = "prod"
aws_region   = "ap-south-1"

# CHANGE THIS to your GitHub owner/repo. The CI role trusts this repository
# and no other.
github_repository = "wasim0028/EstateHub"

# Your IAM user or role, so `kubectl` works from your own machine. Find it with
#   aws sts get-caller-identity
# Do NOT put the identity that runs `apply` here; it is granted admin already.
# admin_principal_arns = ["arn:aws:iam::123456789012:user/you"]

# Restrict the Kubernetes API to your IP once the cluster is up, e.g.
# eks_public_access_cidrs = ["203.0.113.7/32"]

# HTTPS: set both after requesting a certificate in ACM (same region).
# domain_name         = "estatehub.example.com"
# acm_certificate_arn = "arn:aws:acm:ap-south-1:123456789012:certificate/..."

# Multi-AZ follows the environment (on for prod). Override with true/false.
# db_multi_az = false

# enable_prometheus = true

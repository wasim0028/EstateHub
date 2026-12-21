# modules/eks-fargate — an EKS control plane with no EC2 nodes at all.
#
# Every pod runs on Fargate, so there is nothing to patch, scale or SSH into.
# The constraints that come with that, all of which shaped the rest of this repo:
#   * pods only schedule if a Fargate profile selects their namespace
#   * no DaemonSets (so no node-exporter, no Pod Identity agent -> IRSA)
#   * no IMDS for pods (so the ALB controller is told its region and VPC id)
#   * CoreDNS must be switched to Fargate or cluster DNS never comes up

variable "name" { type = string }
variable "kubernetes_version" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "public_subnet_ids" { type = list(string) }
variable "public_access_cidrs" { type = list(string) }
variable "fargate_namespaces" {
  description = "Namespaces whose pods run on Fargate (max 5: the profile selector limit)."
  type        = list(string)

  validation {
    condition     = length(var.fargate_namespaces) <= 5
    error_message = "A Fargate profile holds at most 5 selectors."
  }
}
variable "admin_principal_arns" {
  description = "Extra IAM principals granted cluster-admin. Do NOT list the identity that runs terraform apply; it is granted admin automatically and listing it conflicts."
  type        = list(string)
  default     = []
}

# ── Control plane ────────────────────────────────────────────

data "aws_iam_policy_document" "cluster_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "${var.name}-eks-cluster"
  assume_role_policy = data.aws_iam_policy_document.cluster_trust.json
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_cloudwatch_log_group" "cluster" {
  name              = "/aws/eks/${var.name}/cluster"
  retention_in_days = 30
}

resource "aws_eks_cluster" "this" {
  name     = var.name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  # Access Entries (the API) instead of the aws-auth ConfigMap: IAM-native,
  # auditable in CloudTrail, and cannot be broken by a bad kubectl edit.
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  vpc_config {
    subnet_ids              = concat(var.private_subnet_ids, var.public_subnet_ids)
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.public_access_cidrs
  }

  enabled_cluster_log_types = ["api", "audit", "authenticator"]

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_cloudwatch_log_group.cluster,
  ]
}

# ── IRSA: the cluster's OIDC issuer as an IAM identity provider ─────────

data "tls_certificate" "oidc" {
  url = aws_eks_cluster.this.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "this" {
  url             = aws_eks_cluster.this.identity[0].oidc[0].issuer
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.oidc.certificates[0].sha1_fingerprint]
}

# ── Fargate ──────────────────────────────────────────────────

data "aws_iam_policy_document" "fargate_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["eks-fargate-pods.amazonaws.com"]
    }
  }
}

# This role is what the *Fargate agent* uses to pull images and write logs. It
# is not the application's identity (that is the IRSA role).
resource "aws_iam_role" "fargate" {
  name               = "${var.name}-fargate-pod-execution"
  assume_role_policy = data.aws_iam_policy_document.fargate_trust.json
}

resource "aws_iam_role_policy_attachment" "fargate" {
  role       = aws_iam_role.fargate.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSFargatePodExecutionRolePolicy"
}

# ONE profile with several selectors, not one profile per namespace: the EKS API
# creates Fargate profiles one at a time per cluster, so a for_each over profiles
# fails with ResourceInUseException under Terraform's default parallelism.
# A profile accepts up to 5 selectors.
resource "aws_eks_fargate_profile" "this" {
  cluster_name           = aws_eks_cluster.this.name
  fargate_profile_name   = "all"
  pod_execution_role_arn = aws_iam_role.fargate.arn
  subnet_ids             = var.private_subnet_ids

  dynamic "selector" {
    for_each = toset(var.fargate_namespaces)
    content {
      namespace = selector.value
    }
  }

  depends_on = [aws_iam_role_policy_attachment.fargate]
}

# CoreDNS ships configured for EC2 nodes. computeType=Fargate removes the
# annotation that keeps it off Fargate; without this every pod that resolves a
# name hangs, and the cause is not obvious from any single log.
resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "coredns"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  configuration_values = jsonencode({
    computeType = "Fargate"
    resources = {
      limits   = { cpu = "0.25", memory = "256M" }
      requests = { cpu = "0.25", memory = "256M" }
    }
  })

  depends_on = [aws_eks_fargate_profile.this]
}

# ── Human / CI access ────────────────────────────────────────

resource "aws_eks_access_entry" "admin" {
  for_each      = toset(var.admin_principal_arns)
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = each.value
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin" {
  for_each      = toset(var.admin_principal_arns)
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = each.value
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.admin]
}

output "cluster_name" { value = aws_eks_cluster.this.name }
output "cluster_arn" { value = aws_eks_cluster.this.arn }
output "cluster_endpoint" { value = aws_eks_cluster.this.endpoint }
output "cluster_security_group_id" { value = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id }
output "oidc_provider_arn" { value = aws_iam_openid_connect_provider.this.arn }
output "oidc_provider_url" { value = replace(aws_eks_cluster.this.identity[0].oidc[0].issuer, "https://", "") }

# modules/irsa-role — an IAM role a single Kubernetes ServiceAccount can assume.
#
# This is IRSA (IAM Roles for Service Accounts) rather than EKS Pod Identity on
# purpose: Pod Identity needs a DaemonSet agent on the node, and Fargate has no
# nodes you can run one on. On a Fargate-only cluster IRSA is the mechanism.
#
# The trust policy pins the role to exactly one namespace/ServiceAccount via the
# `sub` claim. Without that condition any pod in the cluster could assume it.

variable "name" { type = string }
variable "oidc_provider_arn" { type = string }
variable "oidc_provider_url" {
  description = "Issuer URL WITHOUT the https:// prefix."
  type        = string
}
variable "namespace" { type = string }
variable "service_account" { type = string }
variable "policy_json" {
  description = "Inline policy document (JSON). Null for none."
  type        = string
  default     = null
}
variable "managed_policy_arns" {
  type    = list(string)
  default = []
}

data "aws_iam_policy_document" "trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = var.name
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "inline" {
  count  = var.policy_json == null ? 0 : 1
  name   = "inline"
  role   = aws_iam_role.this.id
  policy = var.policy_json
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each   = toset(var.managed_policy_arns)
  role       = aws_iam_role.this.name
  policy_arn = each.value
}

output "role_arn" { value = aws_iam_role.this.arn }
output "role_name" { value = aws_iam_role.this.name }

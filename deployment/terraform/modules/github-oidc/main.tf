# modules/github-oidc — lets GitHub Actions push images without a stored key.
#
# GitHub signs a short-lived token for each workflow run; AWS exchanges it for
# temporary credentials if (and only if) the token's `sub` matches below. No
# AWS access key is ever stored in GitHub secrets.
#
# This role can push images and describe the cluster, and nothing else. The
# broader role that runs `terraform apply` is created by scripts/bootstrap.sh.

variable "name" { type = string }
variable "github_repository" {
  description = "owner/repo"
  type        = string
}
variable "branch" {
  type    = string
  default = "main"
}
variable "ecr_repository_arns" { type = list(string) }
variable "cluster_arn" { type = string }

# bootstrap.sh creates the provider (an account can have only one per URL), so
# this module looks it up rather than creating a second one.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

data "aws_iam_policy_document" "trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only this repository, only the main branch or a version tag. A pull
    # request from a fork carries a different sub and is refused.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_repository}:ref:refs/heads/${var.branch}",
        "repo:${var.github_repository}:ref:refs/tags/v*",
      ]
    }
  }
}

resource "aws_iam_role" "ci" {
  name                 = "${var.name}-ci-images"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "permissions" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPull"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = var.ecr_repository_arns
  }

  statement {
    sid       = "DescribeCluster"
    actions   = ["eks:DescribeCluster"]
    resources = [var.cluster_arn]
  }
}

resource "aws_iam_role_policy" "ci" {
  name   = "ci-images"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.permissions.json
}

output "role_arn" { value = aws_iam_role.ci.arn }

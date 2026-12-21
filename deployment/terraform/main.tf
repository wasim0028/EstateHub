data "aws_caller_identity" "current" {}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
  is_prod     = var.environment == "prod"
  account_id  = data.aws_caller_identity.current.account_id

  # Namespaces that must run on Fargate. Five is the profile's selector limit.
  fargate_namespaces = ["kube-system", "argocd", "estatehub", "external-secrets", "monitoring"]

  media_origins = var.domain_name == "" ? ["*"] : ["https://${var.domain_name}"]
}

# ── Network ──────────────────────────────────────────────────

module "vpc" {
  source = "./modules/vpc"

  name               = local.name_prefix
  cidr               = var.vpc_cidr
  az_count           = var.az_count
  single_nat_gateway = var.single_nat_gateway
  cluster_name       = local.name_prefix
}

# ── Kubernetes ───────────────────────────────────────────────

module "eks" {
  source = "./modules/eks-fargate"

  name                 = local.name_prefix
  kubernetes_version   = var.kubernetes_version
  private_subnet_ids   = module.vpc.private_subnet_ids
  public_subnet_ids    = module.vpc.public_subnet_ids
  public_access_cidrs  = var.eks_public_access_cidrs
  fargate_namespaces   = local.fargate_namespaces
  admin_principal_arns = var.admin_principal_arns
}

# ── Data stores ──────────────────────────────────────────────

module "rds" {
  source = "./modules/rds-postgres"

  name                       = local.name_prefix
  vpc_id                     = module.vpc.vpc_id
  db_subnet_group_name       = module.vpc.database_subnet_group_name
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  db_name                    = var.db_name
  username                   = var.db_username
  instance_class             = var.db_instance_class
  allocated_storage          = var.db_allocated_storage
  max_allocated_storage      = var.db_max_allocated_storage
  multi_az                   = coalesce(var.db_multi_az, local.is_prod)
  backup_retention_days      = var.db_backup_retention_days
  deletion_protection        = local.is_prod
  skip_final_snapshot        = !local.is_prod
}

module "media" {
  source = "./modules/s3-media"

  name            = "${local.name_prefix}-media-${local.account_id}"
  allowed_origins = local.media_origins
  force_destroy   = !local.is_prod
}

module "ecr" {
  source = "./modules/ecr"

  name_prefix  = local.name_prefix
  repositories = ["backend", "frontend"]
  force_delete = !local.is_prod
}

# ── Secrets ──────────────────────────────────────────────────

module "secrets" {
  source = "./modules/app-secrets"

  name_prefix             = "${var.project_name}/${var.environment}"
  recovery_window_in_days = local.is_prod ? 7 : 0

  infra_values = {
    DB_HOST                 = module.rds.address
    DB_PORT                 = tostring(module.rds.port)
    DB_NAME                 = module.rds.db_name
    DB_USER                 = module.rds.username
    DB_PASSWORD             = module.rds.password
    AWS_STORAGE_BUCKET_NAME = module.media.bucket_name
    AWS_S3_REGION_NAME      = var.aws_region
  }
}

# ── Workload identities (IRSA) ───────────────────────────────

data "aws_iam_policy_document" "external_secrets" {
  statement {
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = module.secrets.secret_arns
  }
}

module "irsa_external_secrets" {
  source = "./modules/irsa-role"

  name              = "${local.name_prefix}-external-secrets"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  namespace         = "external-secrets"
  service_account   = "external-secrets"
  policy_json       = data.aws_iam_policy_document.external_secrets.json
}

data "aws_iam_policy_document" "backend" {
  statement {
    sid       = "ReadWriteMedia"
    actions   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
    resources = ["${module.media.bucket_arn}/media/*"]
  }

  # Without ListBucket, S3 answers a HEAD for a missing key with 403 instead of
  # 404, and django-storages' "does this filename exist?" check turns into an
  # error on every upload.
  statement {
    sid       = "ListMedia"
    actions   = ["s3:ListBucket"]
    resources = [module.media.bucket_arn]
  }
}

module "irsa_backend" {
  source = "./modules/irsa-role"

  name              = "${local.name_prefix}-backend"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  namespace         = "estatehub"
  service_account   = "backend"
  policy_json       = data.aws_iam_policy_document.backend.json
}

module "irsa_lb_controller" {
  source = "./modules/irsa-role"

  name              = "${local.name_prefix}-lb-controller"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  namespace         = "kube-system"
  service_account   = "aws-load-balancer-controller"

  # AWS's published policy, unmodified (v2.8.2). Re-download it when you
  # upgrade the controller chart; the policy grows with each release.
  policy_json = file("${path.module}/policies/aws-load-balancer-controller.json")
}

# ── CI ───────────────────────────────────────────────────────

module "github_oidc" {
  source = "./modules/github-oidc"

  name                = local.name_prefix
  github_repository   = var.github_repository
  ecr_repository_arns = module.ecr.repository_arns
  cluster_arn         = module.eks.cluster_arn
}

# ── Observability (optional) ─────────────────────────────────

module "prometheus" {
  source = "./modules/prometheus"

  enabled           = var.enable_prometheus
  name              = local.name_prefix
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
}

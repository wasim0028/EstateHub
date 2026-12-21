# Everything scripts/deploy.sh needs, read with `terraform output -json`.

output "aws_region" { value = var.aws_region }
output "aws_account_id" { value = local.account_id }
output "cluster_name" { value = module.eks.cluster_name }
output "vpc_id" { value = module.vpc.vpc_id }
output "ecr_repository_urls" { value = module.ecr.repository_urls }

output "role_arn_lb_controller" { value = module.irsa_lb_controller.role_arn }
output "role_arn_external_secrets" { value = module.irsa_external_secrets.role_arn }
output "role_arn_backend" { value = module.irsa_backend.role_arn }
output "role_arn_ci_images" { value = module.github_oidc.role_arn }

output "app_secret_name" { value = module.secrets.app_secret_name }
output "infra_secret_name" { value = module.secrets.infra_secret_name }

output "media_bucket" { value = module.media.bucket_name }
output "db_endpoint" { value = module.rds.address }

output "prometheus_remote_write_url" { value = module.prometheus.remote_write_url }
output "prometheus_role_arn" { value = module.prometheus.role_arn }

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "domain_name" { value = var.domain_name }
output "acm_certificate_arn" { value = var.acm_certificate_arn }

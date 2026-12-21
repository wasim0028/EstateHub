# modules/prometheus — Amazon Managed Service for Prometheus (AMP).
#
# Fargate has no nodes, so there is no node-exporter and no DaemonSet-based
# scraper. The workable pattern is a single Prometheus running in agent mode
# inside the cluster that remote-writes to AMP. This module creates the
# workspace and the IRSA role that agent uses; the agent itself is the optional
# ArgoCD app in argocd/optional/prometheus-agent.yaml.

variable "enabled" { type = bool }
variable "name" { type = string }
variable "oidc_provider_arn" { type = string }
variable "oidc_provider_url" { type = string }
variable "namespace" {
  type    = string
  default = "monitoring"
}
variable "service_account" {
  type    = string
  default = "prometheus-agent"
}

resource "aws_prometheus_workspace" "this" {
  count = var.enabled ? 1 : 0
  alias = var.name
}

data "aws_iam_policy_document" "remote_write" {
  count = var.enabled ? 1 : 0

  statement {
    actions   = ["aps:RemoteWrite"]
    resources = [aws_prometheus_workspace.this[0].arn]
  }
}

module "irsa" {
  count  = var.enabled ? 1 : 0
  source = "../irsa-role"

  name              = "${var.name}-prometheus-agent"
  oidc_provider_arn = var.oidc_provider_arn
  oidc_provider_url = var.oidc_provider_url
  namespace         = var.namespace
  service_account   = var.service_account
  policy_json       = data.aws_iam_policy_document.remote_write[0].json
}

output "workspace_id" { value = var.enabled ? aws_prometheus_workspace.this[0].id : null }
output "remote_write_url" {
  value = var.enabled ? "${aws_prometheus_workspace.this[0].prometheus_endpoint}api/v1/remote_write" : null
}
output "role_arn" { value = var.enabled ? module.irsa[0].role_arn : null }

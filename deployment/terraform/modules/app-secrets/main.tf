# modules/app-secrets — the two Secrets Manager secrets External Secrets syncs.
#
#   <prefix>/app    DJANGO_SECRET_KEY (generated) and the Razorpay keys, which
#                   YOU set after apply. Terraform never overwrites them.
#   <prefix>/infra  values Terraform knows (DB host/credentials, bucket), kept
#                   in step with the infrastructure on every apply.
#
# Two secrets rather than one because they have opposite owners: a human edits
# the first, Terraform owns the second. One secret means either Terraform
# clobbers your Razorpay keys or infrastructure changes stop propagating.

variable "name_prefix" {
  description = "Secret path prefix, e.g. estatehub/prod"
  type        = string
}
variable "infra_values" {
  type      = map(string)
  sensitive = true
}
variable "recovery_window_in_days" {
  description = "0 deletes immediately (destroy/recreate cycles); 7-30 for production."
  type        = number
  default     = 7
}

resource "random_password" "django_secret_key" {
  length  = 64
  special = false
}

resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.name_prefix}/app"
  description             = "Application secrets. Razorpay keys are set by hand after apply."
  recovery_window_in_days = var.recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id

  secret_string = jsonencode({
    DJANGO_SECRET_KEY       = random_password.django_secret_key.result
    RAZORPAY_KEY_ID         = "REPLACE_ME"
    RAZORPAY_KEY_SECRET     = "REPLACE_ME"
    RAZORPAY_WEBHOOK_SECRET = "REPLACE_ME"
  })

  # After the first apply the Razorpay values belong to you.
  lifecycle {
    ignore_changes = [secret_string]
  }
}

resource "aws_secretsmanager_secret" "infra" {
  name                    = "${var.name_prefix}/infra"
  description             = "Terraform-managed connection details for the app."
  recovery_window_in_days = var.recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "infra" {
  secret_id     = aws_secretsmanager_secret.infra.id
  secret_string = jsonencode(var.infra_values)
}

output "secret_arns" {
  value = [aws_secretsmanager_secret.app.arn, aws_secretsmanager_secret.infra.arn]
}
output "app_secret_name" { value = aws_secretsmanager_secret.app.name }
output "infra_secret_name" { value = aws_secretsmanager_secret.infra.name }

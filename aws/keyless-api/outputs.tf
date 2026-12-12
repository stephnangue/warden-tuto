output "reports_bucket" {
  description = "The bucket the agent may read."
  value       = aws_s3_bucket.reports.id
}

output "payroll_bucket" {
  description = "The bucket it may not."
  value       = aws_s3_bucket.payroll.id
}

output "region" {
  value = var.region
}

output "issuer_url" {
  description = "Where AWS reads Warden's public keys."
  value       = warden_oidc_issuer.this.issuer_url
}

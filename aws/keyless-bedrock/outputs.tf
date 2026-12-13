output "region" {
  value = var.region
}

output "gateway_url" {
  description = "Where the agent sends its Bedrock calls: Warden's bedrock mount."
  value       = "${var.warden_address}${warden_provider_mount.bedrock.mount_url}gateway"
}

output "issuer_url" {
  description = "Where AWS reads Warden's public keys."
  value       = warden_oidc_issuer.this.issuer_url
}

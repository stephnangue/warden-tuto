output "gateway_url" {
  description = "Where the agent sends its GitHub calls: append the API path."
  value       = "${var.warden_address}${trimsuffix(warden_provider_mount.github.mount_url, "/")}/role/${warden_role.for_person.name}/gateway"
}

# put-github-app.sh and enroll.py write here.
output "grants_mount" {
  description = "The OpenBao mount that keeps the grants."
  value       = vault_mount.github.path
}

output "base_url" {
  description = "Where the agent sends its Claude API calls: Warden, in the role claude-coder."
  value       = "${var.warden_address}${trimsuffix(warden_provider_mount.anthropic.mount_url, "/")}/role/${warden_role.coder.name}/gateway"
}

output "workspace" {
  description = "The Anthropic workspace the agent's tokens act in."
  value       = anthropic_workspace.this.name
}

output "service_account" {
  description = "The identity Anthropic sees for coding-agent."
  value       = anthropic_service_account.agent.name
}

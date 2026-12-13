locals {
  gateway = "${var.warden_address}${trimsuffix(warden_provider_mount.deepseek.mount_url, "/")}/role"
}

output "base_url_per_agent" {
  description = "Where an agent sends its calls to use the key stored for it."
  value       = "${local.gateway}/${warden_role.per_agent.name}/gateway"
}

output "base_url_per_team" {
  description = "Where an agent sends its calls to use the key stored for its team."
  value       = "${local.gateway}/${warden_role.per_team.name}/gateway"
}

# put-key.sh reads these.
output "agent_key_paths" {
  description = "Where in OpenBao each agent's own key goes."
  value       = { for name, agent in warden_entity.agent : name => "llm/deepseek/agents/wfe:root:${agent.id}" }
}

output "team_key_paths" {
  description = "Where in OpenBao each team's key goes."
  value       = { for team in distinct([for a in local.agents : a.team]) : team => "llm/deepseek/teams/${team}" }
}

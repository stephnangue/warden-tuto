# OpenBao keeps the bot's token, and gives it only to Warden. Warden holds no
# OpenBao credential: it signs a statement of who is asking, and OpenBao checks
# it with Warden's public keys. OpenBao speaks Vault's API, so the vault_*
# resources of the hashicorp/vault provider set it up.

# Warden signs as itself, on your machine.
resource "warden_oidc_issuer" "this" {
  issuer_url = var.warden_address
}

# OpenBao runs in a container: it fetches Warden's keys through the host, but
# expects the issuer Warden names itself with.
resource "vault_jwt_auth_backend" "warden" {
  path         = "jwt"
  jwks_url     = "${replace(var.warden_address, "127.0.0.1", "host.docker.internal")}/oidc/jwks"
  bound_issuer = var.warden_address
  depends_on   = [warden_oidc_issuer.this]
}

locals {
  # How Warden names an agent's entity to OpenBao: the subject of what it signs.
  agent_subject = "wfe:root:${warden_entity.agent.id}"
}

# Each agent reads the secrets under its own name, and nothing else. OpenBao
# names the agent after the subject it verified, so no agent can reach another's
# path.
resource "vault_policy" "agent_secrets" {
  name   = "warden-agent-secrets"
  policy = <<-EOT
    path "secret/data/agents/{{identity.entity.aliases.${vault_jwt_auth_backend.warden.accessor}.name}}/*" {
      capabilities = ["read"]
    }
  EOT
}

# Any agent's entity Warden signs for may log in: what it may read is decided by
# the policy above.
resource "vault_jwt_auth_backend_role" "warden" {
  backend           = vault_jwt_auth_backend.warden.path
  role_name         = "warden"
  role_type         = "jwt"
  user_claim        = "sub"
  bound_claims      = { sub = "wfe:root:*" }
  bound_claims_type = "glob"
  bound_audiences   = [var.openbao_audience]
  token_policies    = [vault_policy.agent_secrets.name]
  token_ttl         = 300
}

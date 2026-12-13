# OpenBao keeps the DeepSeek keys, and gives each one only to the agents it is
# for. Warden holds no OpenBao credential: it signs a statement of who is
# asking, and OpenBao checks it with Warden's public keys. OpenBao speaks
# Vault's API, so the vault_* resources of the hashicorp/vault provider set it
# up.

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

# ---------------------------------------------------------------------------
# One key per agent
# ---------------------------------------------------------------------------

# Warden signs for the agent's entity: the subject is wfe:root:<entity ID>.
# OpenBao names the agent after the subject it verified, so an agent can read
# the path of that name, and no other.
resource "vault_policy" "per_agent" {
  name   = "llm-per-agent"
  policy = <<-EOT
    path "secret/data/llm/deepseek/agents/{{identity.entity.aliases.${vault_jwt_auth_backend.warden.accessor}.name}}" {
      capabilities = ["read"]
    }
  EOT
}

resource "vault_jwt_auth_backend_role" "per_agent" {
  backend           = vault_jwt_auth_backend.warden.path
  role_name         = "llm-per-agent"
  role_type         = "jwt"
  user_claim        = "sub"
  bound_claims      = { sub = "wfe:root:*" }
  bound_claims_type = "glob"
  bound_audiences   = [var.openbao_audience]
  token_policies    = [vault_policy.per_agent.name]
  token_ttl         = 300
}

# ---------------------------------------------------------------------------
# One key per team
# ---------------------------------------------------------------------------

# Warden signs for the way the agent signed in, and adds its team to the
# statement, under warden_metadata. OpenBao copies it onto the agent's alias,
# and the policy gives the agent the path of its team.
resource "vault_policy" "per_team" {
  name   = "llm-per-team"
  policy = <<-EOT
    path "secret/data/llm/deepseek/teams/{{identity.entity.aliases.${vault_jwt_auth_backend.warden.accessor}.metadata.team}}" {
      capabilities = ["read"]
    }
  EOT
}

resource "vault_jwt_auth_backend_role" "per_team" {
  backend           = vault_jwt_auth_backend.warden.path
  role_name         = "llm-per-team"
  role_type         = "jwt"
  user_claim        = "sub"
  bound_claims      = { sub = "wid:root:*" }
  bound_claims_type = "glob"
  bound_audiences   = [var.openbao_audience]
  claim_mappings    = { "/warden_metadata/team" = "team" }
  token_policies    = [vault_policy.per_team.name]
  token_ttl         = 300
}

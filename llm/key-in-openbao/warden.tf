locals {
  # Registered agents, and the team each one belongs to.
  agents = {
    "coding-agent" = { team = "platform", description = "Writes code with Claude Code." }
    "review-agent" = { team = "platform", description = "Reviews code, with the key of its team." }
    "data-agent"   = { team = "data", description = "Analyses data, with the key of its team." }
  }
}

# ---------------------------------------------------------------------------
# 1. Who the agents are
# ---------------------------------------------------------------------------

# Agents sign in with a JWT. agent-jwt.sh stands in for the platform that
# would issue it, such as Kubernetes or GitHub Actions. Its team claim becomes
# a fact of the sign-in, which a credential spec can read.
resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
  facts                  = { team = "team" }
}

# The agents of record. dev-admins, the group you signed in with on the dev
# server, answers for them.
resource "warden_entity" "agent" {
  for_each    = local.agents
  name        = each.key
  description = each.value.description
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = each.key }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 2. The DeepSeek key, read from OpenBao for each request
# ---------------------------------------------------------------------------

# One source per OpenBao role: Warden signs in as the agent's entity for the
# first, and as its sign-in for the second.
resource "warden_credential_source" "openbao_per_agent" {
  name = "openbao-per-agent"
  type = "hvault"
  config = {
    vault_address   = var.openbao_address
    tls_skip_verify = "true" # a local OpenBao, over http
    auth_method     = "oidc_federation"
    jwt_mount       = vault_jwt_auth_backend.warden.path
    jwt_role        = vault_jwt_auth_backend_role.per_agent.role_name
    audience        = var.openbao_audience
  }
  depends_on = [warden_oidc_issuer.this]
}

resource "warden_credential_source" "openbao_per_team" {
  name = "openbao-per-team"
  type = "hvault"
  config = {
    vault_address   = var.openbao_address
    tls_skip_verify = "true"
    auth_method     = "oidc_federation"
    jwt_mount       = vault_jwt_auth_backend.warden.path
    jwt_role        = vault_jwt_auth_backend_role.per_team.role_name
    audience        = var.openbao_audience
  }
  depends_on = [warden_oidc_issuer.this]
}

# secret/llm/deepseek/agents/wfe:root:<the agent's entity ID>, field api_key. The
# key is served as it is: nothing is minted, because DeepSeek mints nothing.
resource "warden_credential_spec" "per_agent" {
  name   = "llm-per-agent"
  source = warden_credential_source.openbao_per_agent.name
  config = {
    mint_method          = "static_apikey"
    subject_token_source = "warden_entity"
    kv2_mount            = "secret"
    secret_path          = "llm/deepseek/agents/wfe:root:{{agent.entity_id}}"
  }
}

# secret/llm/deepseek/teams/<the agent's team>, field api_key.
resource "warden_credential_spec" "per_team" {
  name   = "llm-per-team"
  source = warden_credential_source.openbao_per_team.name
  config = {
    mint_method               = "static_apikey"
    subject_token_source      = "warden_identity"
    assertion_metadata_claims = "team"
    kv2_mount                 = "secret"
    secret_path               = "llm/deepseek/teams/{{agent.team}}"
  }
}

# ---------------------------------------------------------------------------
# 3. What the agents may do
# ---------------------------------------------------------------------------

# DeepSeek has no backend of its own in Warden: the generic rest provider
# fronts it, through DeepSeek's Anthropic-compatible API, which Claude Code can
# call. The key goes in the Authorization header, which is the default.
resource "warden_provider_mount" "deepseek" {
  path        = "deepseek"
  type        = "rest"
  description = "The DeepSeek API, through its Anthropic-compatible endpoint."
  config = {
    base_url       = "https://api.deepseek.com/anthropic"
    auto_auth_path = warden_auth_jwt.agents.mount_path
    timeout        = "120s" # model calls outlast the 30s default
  }
}

# Messages with the flash model, which DeepSeek also serves for the claude-haiku
# and claude-sonnet names. Warden reads the model in each request: the pricier
# deepseek-v4-pro, which DeepSeek serves for claude-opus, never leaves Warden.
resource "warden_policy" "flash" {
  name   = "llm-models"
  policy = <<-EOT
    path "deepseek/role/+/gateway/v1/messages*" {
      capabilities = ["create"]
      condition    = <<-CEL
        has(request.data.model) &&
        (request.data.model.startsWith("deepseek-flash") ||
         request.data.model.startsWith("claude-sonnet-") ||
         request.data.model.startsWith("claude-haiku-"))
      CEL
    }
  EOT
}

resource "warden_role" "per_agent" {
  name           = "llm-per-agent"
  description    = "DeepSeek, with the key stored for the calling agent."
  policies       = [warden_policy.flash.name]
  cred_spec_name = warden_credential_spec.per_agent.name
  provider_path  = warden_provider_mount.deepseek.mount_path
}

resource "warden_role" "per_team" {
  name           = "llm-per-team"
  description    = "DeepSeek, with the key stored for the calling agent's team."
  policies       = [warden_policy.flash.name]
  cred_spec_name = warden_credential_spec.per_team.name
  provider_path  = warden_provider_mount.deepseek.mount_path
}

resource "warden_group" "llm_users" {
  name    = "llm-users"
  type    = "static"
  roles   = [warden_role.per_agent.name, warden_role.per_team.name]
  members = [for agent in warden_entity.agent : { entity = agent.name }]
}

# ---------------------------------------------------------------------------
# 4. A record of every call
# ---------------------------------------------------------------------------

resource "warden_audit_device" "log" {
  path = "audit-log"
  type = "file"
  config = {
    file_path    = abspath("${path.module}/audit.log")
    flush_period = "1s"
  }
}

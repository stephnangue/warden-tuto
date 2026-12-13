locals {
  warden_role = "claude-coder"

  # Both are registered, and both hold the role in Warden. Anthropic's
  # federation rule (anthropic.tf) trusts coding-agent alone.
  agents = {
    "coding-agent" = "Writes code with Claude Code."
    "review-agent" = "Reviews code. Nobody asked Anthropic to trust it."
  }
}

# ---------------------------------------------------------------------------
# 1. Warden signs assertions that Anthropic can check
# ---------------------------------------------------------------------------

# Anthropic never fetches this URL: it has Warden's keys inline. It is only
# the iss of each assertion, which the federation issuer must name.
resource "warden_oidc_issuer" "this" {
  issuer_url = "https://${local.name}.internal"
}

# ---------------------------------------------------------------------------
# 2. Who the agents are
# ---------------------------------------------------------------------------

# Agents sign in with a JWT. agent-jwt.sh stands in for the platform that
# would issue it, such as Kubernetes or GitHub Actions.
resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
}

# The agents of record. dev-admins, the group you signed in with on the dev
# server, answers for them.
resource "warden_entity" "agent" {
  for_each    = local.agents
  name        = each.key
  description = each.value
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = each.key }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 3. The Anthropic credential, with no API key
# ---------------------------------------------------------------------------

resource "warden_credential_source" "anthropic" {
  name = "anthropic"
  type = "anthropic"
  config = {
    auth_method     = "oidc_federation"
    organization_id = var.anthropic_organization_id
    audience        = local.audience
  }
  depends_on = [warden_oidc_issuer.this]
}

resource "warden_credential_spec" "coder" {
  name   = "claude-coder"
  source = warden_credential_source.anthropic.name
  config = {
    subject_token_source = "warden_entity"
    federation_rule_id   = anthropic_federation_rule.coding_agent.id
    service_account_id   = anthropic_service_account.agent.id
  }
}

# ---------------------------------------------------------------------------
# 4. What the agents may do
# ---------------------------------------------------------------------------

resource "warden_provider_mount" "anthropic" {
  path        = "anthropic"
  type        = "anthropic"
  description = "The Claude API."
  config      = { auto_auth_path = warden_auth_jwt.agents.mount_path }
}

# Messages and token counting with Sonnet or Haiku, and the list of models.
# Warden reads the model in each request: anything else never reaches
# Anthropic.
resource "warden_policy" "sonnet_haiku" {
  name   = "claude-sonnet-haiku"
  policy = <<-EOT
    path "anthropic/role/+/gateway/v1/messages*" {
      capabilities = ["create"]
      condition    = <<-CEL
        has(request.data.model) &&
        (request.data.model.startsWith("claude-sonnet-") ||
         request.data.model.startsWith("claude-haiku-"))
      CEL
    }

    path "anthropic/role/+/gateway/v1/models*" {
      capabilities = ["read"]
    }
  EOT
}

resource "warden_role" "coder" {
  name           = local.warden_role
  description    = "Claude, with Sonnet and Haiku, billed to the tutorial's workspace."
  policies       = [warden_policy.sonnet_haiku.name]
  cred_spec_name = warden_credential_spec.coder.name
  provider_path  = warden_provider_mount.anthropic.mount_path
}

resource "warden_group" "coders" {
  name    = "coders"
  type    = "static"
  roles   = [warden_role.coder.name]
  members = [for agent in warden_entity.agent : { entity = agent.name }]
}

# ---------------------------------------------------------------------------
# 5. A record of every call
# ---------------------------------------------------------------------------

resource "warden_audit_device" "log" {
  path = "audit-log"
  type = "file"
  config = {
    file_path    = abspath("${path.module}/audit.log")
    flush_period = "1s"
  }
}

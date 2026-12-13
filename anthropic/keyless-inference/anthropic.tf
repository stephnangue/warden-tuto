locals {
  name = "warden-keyless-${random_id.suffix.hex}"

  # The aud of Warden's assertions, and the one the federation rule asks for.
  audience = "https://api.anthropic.com"
}

resource "random_id" "suffix" {
  byte_length = 4
}

# ---------------------------------------------------------------------------
# 1. Where the agent's tokens are spent
# ---------------------------------------------------------------------------

# Destroying a workspace, a service account, an issuer or a rule archives it.
# deletion_protection = false lets `terraform destroy` do that.
resource "anthropic_workspace" "this" {
  name                = local.name
  deletion_protection = false
}

# The identity Anthropic sees: no key, no login. Tokens minted for it act in
# the workspace above, and nowhere else.
resource "anthropic_service_account" "agent" {
  name                = "${local.name}-coding-agent"
  description         = "coding-agent, through Warden."
  deletion_protection = false
}

resource "anthropic_workspace_service_account" "agent" {
  workspace_id       = anthropic_workspace.this.id
  service_account_id = anthropic_service_account.agent.id
  workspace_role     = "workspace_developer"
}

# ---------------------------------------------------------------------------
# 2. Anthropic trusts Warden's signature
# ---------------------------------------------------------------------------

# Warden's public keys, read from Warden and handed to Anthropic inline:
# Anthropic never connects to Warden, so Warden can stay on your laptop.
data "http" "jwks" {
  url        = "${var.warden_address}/oidc/jwks"
  depends_on = [warden_oidc_issuer.this]

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Warden answered ${self.status_code} for /oidc/jwks."
    }
  }
}

resource "anthropic_federation_issuer" "warden" {
  name       = local.name
  issuer_url = warden_oidc_issuer.this.issuer_url
  jwks = {
    inline = { keys = jsonencode(jsondecode(data.http.jwks.response_body).keys) }
  }
  deletion_protection = false
}

# ---------------------------------------------------------------------------
# 3. For one agent, in one Warden role
# ---------------------------------------------------------------------------

resource "anthropic_federation_rule" "coding_agent" {
  name      = "${local.name}-coding-agent"
  issuer_id = anthropic_federation_issuer.warden.id

  match = {
    audience = local.audience
    # The agent: the entity registered in warden.tf, and no other.
    subject_prefix = "wfe:root:${warden_entity.agent["coding-agent"].id}"
    # The Warden role it acts under.
    claims = { warden_role = "root/${local.warden_role}" }
  }

  # Messages, token counting and models: inference, and nothing else.
  oauth_scope            = "workspace:inference"
  token_lifetime_seconds = 900
  workspace_id           = anthropic_workspace.this.id
  target = {
    service_account = { service_account_id = anthropic_service_account.agent.id }
  }
  deletion_protection = false

  depends_on = [anthropic_workspace_service_account.agent]
}

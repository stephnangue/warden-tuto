# ---------------------------------------------------------------------------
# 1. Who calls: an agent, and the person it works for
# ---------------------------------------------------------------------------

# Agents sign in with a JWT. agent-jwt.sh stands in for the platform that
# would issue it, such as Kubernetes or GitHub Actions.
resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
}

# People sign in with their identity provider, which sign-in.sh stands in for.
# Their ID token says which agent they let act for them, in the claim may_act:
# the mount publishes it as the fact authorized_agent.
resource "warden_auth_jwt" "people" {
  path                   = "people"
  entity_kind            = "human"
  jwt_validation_pubkeys = [file("${path.module}/person.pub.pem")]
  bound_issuer           = "https://idp.example.com"
  bound_audiences        = ["warden"]
  facts                  = { "/may_act/sub" = "authorized_agent" }
}

# The agent of record. dev-admins, the group you signed in with on the dev
# server, answers for it.
resource "warden_entity" "agent" {
  name        = "dev-agent"
  description = "Works on GitHub for the person who uses it."
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = "dev-agent" }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 2. A token of the person, from the grant they gave
# ---------------------------------------------------------------------------

# The hvault type serves OpenBao as well as Vault.
resource "warden_credential_source" "openbao" {
  name = "openbao"
  type = "hvault"
  config = {
    vault_address   = var.openbao_address
    tls_skip_verify = "true" # a local OpenBao, over http
    auth_method     = "oidc_federation"
    jwt_mount       = vault_jwt_auth_backend.warden.path
    jwt_role        = vault_jwt_auth_backend_role.person.role_name
    audience        = var.openbao_audience
  }
  depends_on = [warden_oidc_issuer.this]
}

# Warden signs for the person (assertion_user_claims), with the agent in act,
# and reads the grant named after them: github/creds/<their ID>. The engine
# answers with an access token of theirs, which it refreshes when it expires.
resource "warden_credential_spec" "grant" {
  name   = "github-grant"
  source = warden_credential_source.openbao.name
  config = {
    mint_method           = "oauth2"
    subject_token_source  = "warden_identity"
    assertion_user_claims = "sub"
    oauth2_mount          = vault_mount.github.path
    credential_name       = "{{user.sub}}"
  }
}

resource "warden_credential_source" "github" {
  name = "github"
  type = "github"
  config = {
    github_url = "https://api.github.com"
  }
}

# The token GitHub sees: the person's, read through the spec above.
resource "warden_credential_spec" "person" {
  name   = "github-person"
  source = warden_credential_source.github.name
  config = {
    mint_method = "pat"
    secret_spec = warden_credential_spec.grant.name
  }
}

# ---------------------------------------------------------------------------
# 3. What the agent may do, and for whom
# ---------------------------------------------------------------------------

resource "warden_provider_mount" "github" {
  path        = "github"
  type        = "github"
  description = "The GitHub API, as the person the agent works for."
  config = {
    github_url     = "https://api.github.com"
    auto_auth_path = warden_auth_jwt.agents.mount_path
    user_auth_path = warden_auth_jwt.people.mount_path
  }
}

# Reads only, and only for a person whose ID token names this agent in may_act.
resource "warden_policy" "for_person" {
  name   = "github-for-person"
  policy = <<-EOT
    path "github/role/+/gateway/*" {
      capabilities = ["read"]
      condition    = "user.present && has(user.metadata.authorized_agent) && user.metadata.authorized_agent == agent.principal"
    }
  EOT
}

resource "warden_role" "for_person" {
  name           = "github-for-person"
  description    = "Reads GitHub as the person signed in, with the access they granted: GitHub shows them, through the GitHub App. Send their ID token with each call. Reads only."
  policies       = [warden_policy.for_person.name]
  cred_spec_name = warden_credential_spec.person.name
  provider_path  = warden_provider_mount.github.mount_path
}

resource "warden_group" "dev_agents" {
  name    = "dev-agents"
  type    = "static"
  roles   = [warden_role.for_person.name]
  members = [{ entity = warden_entity.agent.name }]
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

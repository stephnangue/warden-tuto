locals {
  # Each role acts for the verified user of the request, with one kind of token.
  user_roles = {
    gitlab-as-user = {
      mint_method = "impersonation_token"
      token       = "The token is hidden from them."
    }
    gitlab-as-user-visible = {
      mint_method = "user_personal_access_token"
      token       = "The token appears in their GitLab settings."
    }
  }
}

# ---------------------------------------------------------------------------
# 1. Who calls: an agent, and the person it works for
# ---------------------------------------------------------------------------

resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
}

# People sign in with GitLab itself, through one OAuth application.
resource "warden_auth_jwt" "people" {
  path                  = "people"
  entity_kind           = "human"
  oidc_discovery_url    = var.gitlab_url
  oidc_discovery_ca_pem = file(var.gitlab_ca_file)
  bound_audiences       = [gitlab_application.people.application_id]
  facts                 = { groups_direct = "groups" }
}

resource "warden_entity" "agent" {
  name        = "dev-agent"
  description = "Reads pipelines and files issues in GitLab."
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = "dev-agent" }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 2. Tokens of a bot, whose own token stays in OpenBao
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
    jwt_role        = vault_jwt_auth_backend_role.warden.role_name
    audience        = var.openbao_audience
  }
}

# Each agent's bot token is at a path of its own, which names the agent's entity
# as Warden names it to OpenBao. OpenBao lets each agent read its own path only.
resource "warden_credential_spec" "bot_token" {
  name   = "gitlab-bot-token"
  source = warden_credential_source.openbao.name
  config = {
    mint_method          = "kv2_read"
    kv2_mount            = "secret"
    secret_path          = "agents/wfe:root:{{agent.entity_id}}/gitlab-bot"
    subject_token_source = "warden_entity" # Warden signs for the agent's entity (openbao.tf)
  }
}

resource "warden_credential_source" "gitlab_bot" {
  name = "gitlab-bot"
  type = "gitlab"
  config = {
    gitlab_address = var.gitlab_url
    ca_data        = filebase64(var.gitlab_ca_file)
    auth_method    = "pat"
    secret_spec    = warden_credential_spec.bot_token.name
    secret_field   = "token"
  }
}

resource "warden_credential_spec" "ci_read" {
  name   = "gitlab-ci-read"
  source = warden_credential_source.gitlab_bot.name
  config = {
    mint_method = "personal_access_token"
    project_ids = gitlab_project.project.id
    permissions = "read_pipeline,read_job,read_project"
    ttl         = "1h"
  }
}

# ---------------------------------------------------------------------------
# 3. Tokens of the person the agent works for
# ---------------------------------------------------------------------------

# Root's token, with the scope api (secrets/warden.token). Warden stores it,
# since it revokes each token at the end of its ttl, and rotates it.
resource "warden_credential_source" "gitlab_admin" {
  name            = "gitlab-admin"
  type            = "gitlab"
  rotation_period = var.rotation_period
  config = {
    gitlab_address      = var.gitlab_url
    ca_data             = filebase64(var.gitlab_ca_file)
    auth_method         = "pat"
    user_tokens_enabled = "true"
  }
  config_wo         = { personal_access_token = var.gitlab_admin_token }
  config_wo_version = 1
}

resource "warden_credential_spec" "as_user" {
  for_each = local.user_roles

  name   = each.key
  source = warden_credential_source.gitlab_admin.name
  config = {
    mint_method               = each.value.mint_method
    project_ids               = gitlab_project.project.id
    permissions               = "read_pipeline,read_job,read_project,read_work_item,create_work_item"
    ttl                       = "1h"
    delegated_user_auth_mount = warden_auth_jwt.people.mount_path
    delegated_user_claim      = "sub"
    gitlab_user_lookup        = "id" # GitLab signed the user in, so sub is their GitLab ID
  }
}

# ---------------------------------------------------------------------------
# 4. What the agent may do
# ---------------------------------------------------------------------------

resource "warden_provider_mount" "gitlab" {
  path        = "gitlab"
  type        = "gitlab"
  description = "GitLab: pipelines and issues of team/project."
  config = {
    gitlab_address = var.gitlab_url
    ca_data        = filebase64(var.gitlab_ca_file)
    auto_auth_path = warden_auth_jwt.agents.mount_path
    user_auth_path = warden_auth_jwt.people.mount_path
  }
}

resource "warden_policy" "ci_read" {
  name   = "gitlab-ci-read"
  policy = <<-EOT
    path "gitlab/role/+/gateway/api/v4/*" {
      capabilities = ["read"]
    }
  EOT
}

# The agent may act only for members of the GitLab group "team".
resource "warden_policy" "as_user" {
  name   = "gitlab-as-user"
  policy = <<-EOT
    path "gitlab/role/+/gateway/api/v4/*" {
      capabilities = ["read", "create", "update"]
      condition    = "user.present && (',' + user.metadata.groups + ',').contains(',team,')"
    }
  EOT
}

resource "warden_role" "ci_reader" {
  name           = "gitlab-ci-reader"
  description    = "Reads the pipelines of team/project, as the bot ci-bot. Needs nobody signed in."
  policies       = [warden_policy.ci_read.name]
  cred_spec_name = warden_credential_spec.ci_read.name
  provider_path  = warden_provider_mount.gitlab.mount_path
}

resource "warden_role" "as_user" {
  for_each = local.user_roles

  name           = each.key
  description    = "Reads pipelines and files issues in team/project, as the person signed in: GitLab shows them as the author. Send their ID token with each call. ${each.value.token}"
  policies       = [warden_policy.as_user.name]
  cred_spec_name = warden_credential_spec.as_user[each.key].name
  provider_path  = warden_provider_mount.gitlab.mount_path
}

resource "warden_group" "dev_agents" {
  name    = "dev-agents"
  type    = "static"
  roles   = concat([warden_role.ci_reader.name], [for r in warden_role.as_user : r.name])
  members = [{ entity = warden_entity.agent.name }]
}

# ---------------------------------------------------------------------------
# 5. A record of every call: GitLab only sees the user
# ---------------------------------------------------------------------------

resource "warden_audit_device" "log" {
  path = "audit-log"
  type = "file"
  config = {
    file_path    = abspath("${path.module}/audit.log")
    flush_period = "1s"
  }
}

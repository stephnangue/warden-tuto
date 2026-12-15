# ---------------------------------------------------------------------------
# 1. Who calls: the agent
# ---------------------------------------------------------------------------

resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
}

resource "warden_entity" "agent" {
  name        = "dev-agent"
  description = "Ships the issues of team/notes as merge requests."
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = "dev-agent" }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 2. Its tokens: fine-grained, of its own GitLab account
# ---------------------------------------------------------------------------

# The service account's classic token (gitlab.tf). Warden stores it, rotates
# it, and uses it only to create the tokens below.
resource "warden_credential_source" "agent" {
  name            = "gitlab-dev-agent"
  type            = "gitlab"
  rotation_period = var.rotation_period
  config = {
    gitlab_address = var.gitlab_url
    ca_data        = filebase64(var.gitlab_ca_file)
    auth_method    = "pat"
  }
  config_wo         = { personal_access_token = gitlab_personal_access_token.agent.token }
  config_wo_version = 1
}

# One token per hour, for team/notes only, with what shipping an issue takes:
# git both ways, the issue, merge requests, and the pipelines' logs. Nothing to
# create issues, change settings or delete branches.
resource "warden_credential_spec" "developer" {
  name   = "gitlab-developer"
  source = warden_credential_source.agent.name
  config = {
    mint_method = "personal_access_token"
    project_ids = gitlab_project.notes.id
    permissions = join(",", [
      "download_code", "push_code", "read_project", "read_branch",
      "read_work_item",
      "read_merge_request", "create_merge_request", "update_merge_request", "merge_merge_request",
      "read_pipeline", "read_job",
    ])
    ttl = "1h"
  }
}

# ---------------------------------------------------------------------------
# 3. What the agent may do
# ---------------------------------------------------------------------------

resource "warden_provider_mount" "gitlab" {
  path        = "gitlab"
  type        = "gitlab"
  description = "GitLab: the projects of the group team."
  config = {
    gitlab_address = var.gitlab_url
    ca_data        = filebase64(var.gitlab_ca_file)
    auto_auth_path = warden_auth_jwt.agents.mount_path
  }
}

# Git paths have no role in them: git names the role as its user name.
# The token reaches team/notes only, so it sets that limit, for git and the API.
resource "warden_policy" "developer" {
  name   = "gitlab-developer"
  policy = <<-EOT
    path "gitlab/gateway/team/*" {
      capabilities = ["read", "create"]
    }

    path "gitlab/role/+/gateway/api/v4/*" {
      capabilities = ["read", "update"]
    }

    # Every merge request the agent opens names the issue it works on. A
    # project has two names, its ID and its path, and the policy sees the path
    # decoded: one rule for each.
    path "gitlab/role/+/gateway/api/v4/projects/+/merge_requests" {
      capabilities = ["read", "create"]
      condition    = "${local.names_an_issue}"
    }
    path "gitlab/role/+/gateway/api/v4/projects/team/+/merge_requests" {
      capabilities = ["read", "create"]
      condition    = "${local.names_an_issue}"
    }
  EOT
}

locals {
  names_an_issue = "request.operation != 'create' || (has(request.data.description) && request.data.description.matches('#[0-9]+'))"
}

# How to ship an issue, which the agent reads from Warden.
resource "warden_skill" "ship" {
  name        = "ship-an-issue"
  description = "Ship a GitLab issue: one merge request per part into an integration branch, each merged once its pipeline passes, then one into main for a person to merge."
  category    = "custom"
  body        = file("${path.module}/ship-an-issue.md")
  requires    = ["gitlab"]
}

resource "warden_role" "developer" {
  name           = "gitlab-developer"
  description    = "Develops team/notes as the GitLab service account dev-agent: clones, pushes branches, opens merge requests that name their issue, and merges them once their pipeline passes. Can't merge into main."
  policies       = [warden_policy.developer.name]
  cred_spec_name = warden_credential_spec.developer.name
  provider_path  = warden_provider_mount.gitlab.mount_path
  skill          = warden_skill.ship.name
}

resource "warden_group" "dev_agents" {
  name    = "dev-agents"
  type    = "static"
  roles   = [warden_role.developer.name]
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

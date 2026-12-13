# GitLab as the tutorial needs it: a group and its project, two people, a bot,
# and the OAuth application people sign in with. Terraform signs in as root,
# with the token GitLab wrote to secrets/terraform.token when it started.

# ---------------------------------------------------------------------------
# 1. Where the agent works: team/project
# ---------------------------------------------------------------------------

resource "gitlab_group" "team" {
  name             = "team"
  path             = "team"
  visibility_level = "private"
}

resource "gitlab_project" "project" {
  name                   = "project"
  namespace_id           = gitlab_group.team.id
  visibility_level       = "private"
  initialize_with_readme = true
}

# A pipeline to read. No runner takes its job, so it stays pending: that is
# enough to read it.
resource "gitlab_repository_file" "ci" {
  project        = gitlab_project.project.id
  branch         = gitlab_project.project.default_branch
  file_path      = ".gitlab-ci.yml"
  encoding       = "text"
  commit_message = "Add a pipeline"
  content        = <<-EOT
    test:
      script: echo "The tests pass."
  EOT
}

# ---------------------------------------------------------------------------
# 2. The people the agent works for
# ---------------------------------------------------------------------------

locals {
  # alice is in the group "team", so the agent may act for her. bob works on
  # the project too, but is not in the group: the agent may not act for him.
  people = {
    alice = { name = "Alice", in_team = true }
    bob   = { name = "Bob", in_team = false }
  }
}

resource "random_password" "people" {
  length  = 20
  special = false
}

resource "gitlab_user" "person" {
  for_each = local.people

  name              = each.value.name
  username          = each.key
  email             = "${each.key}@example.com"
  password          = random_password.people.result
  skip_confirmation = true
}

resource "gitlab_group_membership" "team" {
  for_each = { for k, p in local.people : k => p if p.in_team }

  group_id     = gitlab_group.team.id
  user_id      = gitlab_user.person[each.key].id
  access_level = "developer"
}

resource "gitlab_project_membership" "outside_team" {
  for_each = { for k, p in local.people : k => p if !p.in_team }

  project      = gitlab_project.project.id
  user_id      = gitlab_user.person[each.key].id
  access_level = "developer"
}

# People sign in to GitLab with this application, through sign-in.py. The ID
# token GitLab gives them names it as its audience, which the "people" auth
# mount checks. Not confidential: a script on a laptop keeps no secret, so it
# proves itself with PKCE instead.
resource "gitlab_application" "people" {
  name         = "Warden"
  redirect_url = var.oauth_redirect_url
  scopes       = ["openid", "profile"]
  confidential = false
}

# ---------------------------------------------------------------------------
# 3. The bot, whose token Warden reads from OpenBao
# ---------------------------------------------------------------------------

resource "gitlab_user" "bot" {
  name                  = "CI bot"
  username              = "ci-bot"
  email                 = "ci-bot@example.com"
  force_random_password = true
  skip_confirmation     = true
}

resource "gitlab_project_membership" "bot" {
  project      = gitlab_project.project.id
  user_id      = gitlab_user.bot.id
  access_level = "reporter"
}

# A classic token: the provider cannot create fine-grained ones yet. Warden
# creates the bot's fine-grained tokens with it.
resource "gitlab_personal_access_token" "bot" {
  user_id = gitlab_user.bot.id
  name    = "warden"
  scopes  = ["api"]

  rotation_configuration = {
    expiration_days    = 30
    rotate_before_days = 7
  }
}

# dev-agent's copy, at its own path (openbao.tf).
resource "vault_kv_secret_v2" "bot" {
  mount     = "secret"
  name      = "agents/${local.agent_subject}/gitlab-bot"
  data_json = jsonencode({ token = gitlab_personal_access_token.bot.token })
}

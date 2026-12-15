# GitLab as the tutorial needs it: a group with two projects, an issue, the
# agent's own account, and the runner. Terraform signs in as root, with the
# token GitLab wrote to secrets/terraform.token when it started.

# ---------------------------------------------------------------------------
# 1. Where the agent works: team/notes, and team/website next to it
# ---------------------------------------------------------------------------

resource "gitlab_group" "team" {
  name             = "team"
  path             = "team"
  visibility_level = "private"
}

# main is protected, as in any new project: only Maintainers push or merge to
# it. A merge request merges only once its pipeline passes.
resource "gitlab_project" "notes" {
  name                                  = "notes"
  namespace_id                          = gitlab_group.team.id
  visibility_level                      = "private"
  only_allow_merge_if_pipeline_succeeds = true
  remove_source_branch_after_merge      = true
}

# The code, in one commit on main: the files of ./project.
resource "gitlab_repository_files" "notes" {
  project        = gitlab_project.notes.id
  branch         = "main"
  commit_message = "A small note keeper"

  file = [for f in fileset("${path.module}/project", "**") : {
    file_path = f
    content   = file("${path.module}/project/${f}")
  }]
}

# Another project of the group, which the agent's token doesn't reach.
resource "gitlab_project" "website" {
  name                   = "website"
  namespace_id           = gitlab_group.team.id
  visibility_level       = "private"
  initialize_with_readme = true
}

# ---------------------------------------------------------------------------
# 2. The work: an issue, assigned to the agent
# ---------------------------------------------------------------------------

resource "gitlab_project_issue" "tags" {
  project      = gitlab_project.notes.id
  title        = "Tag notes"
  assignee_ids = [gitlab_instance_service_account.agent.service_account_id]
  description = chomp(<<-EOT
    Let people tag their notes, and list the notes that have a tag.

    Ship it in three parts, each its own merge request:

    1. **Storage.** A note has a list of tags, saved with it: `add()` takes them. Notes saved
       before this change have none.
    2. **Command line.** `notes add "text" --tag work --tag urgent` saves a note with tags.
       `notes list --tag work` lists only the notes tagged `work`. `notes list` shows a note's
       tags after its text, as `1: buy milk [work, urgent]`, and a note without tags as before.
    3. **Docs.** The README explains tags.

    Parts 1 and 2 come with tests.
  EOT
  )

  depends_on = [gitlab_repository_files.notes]
}

# ---------------------------------------------------------------------------
# 3. The agent's own account: a service account, Developer in the group
# ---------------------------------------------------------------------------

# GitLab shows a service account as a bot, and it reaches only the projects and
# groups it is a member of.
resource "gitlab_instance_service_account" "agent" {
  name     = "Dev agent"
  username = "dev-agent"
}

# Developer, as a teammate: it can push branches and merge merge requests, but
# not to main.
resource "gitlab_group_membership" "agent" {
  group_id     = gitlab_group.team.id
  user_id      = gitlab_instance_service_account.agent.service_account_id
  access_level = "developer"
}

# A classic token, which Warden's source stores and rotates (warden.tf).
# Warden creates fine-grained tokens of the service account with it. The
# provider can't create fine-grained tokens yet.
resource "gitlab_personal_access_token" "agent" {
  user_id = gitlab_instance_service_account.agent.service_account_id
  name    = "warden"
  scopes  = ["api"]
}

# ---------------------------------------------------------------------------
# 4. The runner, which runs every pipeline of the instance
# ---------------------------------------------------------------------------

resource "gitlab_user_runner" "runner" {
  runner_type = "instance_type"
  description = "ship-a-feature"
  untagged    = true
}

# The runner container (docker-compose.yml) reads this file as it appears.
resource "local_sensitive_file" "runner_config" {
  filename        = "${path.module}/runner/config.toml"
  file_permission = "0600"
  content         = <<-EOT
    concurrent = 2

    [[runners]]
      name        = "ship-a-feature"
      url         = "${var.gitlab_url}"
      token       = "${gitlab_user_runner.runner.token}"
      tls-ca-file = "/etc/gitlab-tls/ca.pem"
      executor    = "shell"
  EOT
}

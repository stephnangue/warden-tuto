output "project" {
  description = "The project the agent works on."
  value       = gitlab_project.notes.web_url
}

output "issue" {
  description = "The issue the agent ships."
  value       = gitlab_project_issue.tags.web_url
}

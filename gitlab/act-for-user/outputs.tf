output "project" {
  description = "The project the agent works on."
  value       = gitlab_project.project.path_with_namespace
}

output "oauth_application_id" {
  description = "The OAuth application people sign in with, and the audience of their ID tokens."
  value       = gitlab_application.people.application_id
}

output "people_password" {
  description = "The password of alice and bob: terraform output -raw people_password"
  value       = random_password.people.result
  sensitive   = true
}

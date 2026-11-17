output "html_url" {
  description = "HTTPS URL of the created repository."
  value       = github_repository.this.html_url
}

output "ssh_clone_url" {
  description = "SSH clone URL of the created repository."
  value       = github_repository.this.ssh_clone_url
}

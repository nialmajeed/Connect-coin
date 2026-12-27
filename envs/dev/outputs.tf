output "phone_number" {
  description = "Inbound number customers call."
  value       = module.contact_centre.phone_number
}

output "connect_instance_id" {
  description = "Connect instance ID."
  value       = module.contact_centre.connect_instance_id
}

output "announcement_api_url" {
  description = "Announcement admin API base URL."
  value       = module.contact_centre.announcement_api_url
}

output "announcement_api_key" {
  description = "Announcement API key. Show with: terraform output -raw announcement_api_key"
  value       = module.contact_centre.announcement_api_key
  sensitive   = true
}

output "sample_user_passwords" {
  description = "Sample user passwords (dev)."
  value       = module.contact_centre.sample_user_passwords
  sensitive   = true
}

output "knowledge_base_bucket" {
  description = "Knowledge base bucket."
  value       = module.contact_centre.knowledge_base_bucket
}

output "athena_workgroup" {
  description = "Athena workgroup."
  value       = module.contact_centre.athena_workgroup
}

output "connect_instance_id" {
  description = "Connect instance ID."
  value       = module.connect_core.instance_id
}

output "phone_number" {
  description = "Inbound phone number customers call."
  value       = module.connect_core.phone_number
}

output "announcement_api_url" {
  description = "Base URL of the announcement admin API."
  value       = module.announcements.api_url
}

output "announcement_api_key" {
  description = "API key for the announcement API (x-api-key header)."
  value       = module.announcements.api_key
  sensitive   = true
}

output "sample_user_passwords" {
  description = "Initial passwords of sample users."
  value       = module.connect_core.sample_user_passwords
  sensitive   = true
}

output "knowledge_base_bucket" {
  description = "Bucket holding knowledge base documents."
  value       = module.ai_agent.knowledge_base_bucket
}

output "athena_workgroup" {
  description = "Athena workgroup for analytics queries."
  value       = module.data_lake.athena_workgroup_name
}

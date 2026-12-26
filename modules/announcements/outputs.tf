output "table_name" {
  description = "Announcements table name."
  value       = aws_dynamodb_table.this.name
}

output "reader_function_arn" {
  description = "Announcement reader Lambda ARN."
  value       = module.reader.function_arn
}

output "api_url" {
  description = "Base URL of the announcement API."
  value       = aws_api_gateway_stage.this.invoke_url
}

output "api_key" {
  description = "API key for the announcement API (send in the x-api-key header)."
  value       = aws_api_gateway_api_key.this.value
  sensitive   = true
}

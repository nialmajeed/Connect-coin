output "table_name" {
  description = "Repeat caller DynamoDB table name."
  value       = aws_dynamodb_table.this.name
}

output "table_arn" {
  description = "Repeat caller DynamoDB table ARN."
  value       = aws_dynamodb_table.this.arn
}

output "function_arn" {
  description = "Repeat caller Lambda ARN."
  value       = module.lambda.function_arn
}

output "function_name" {
  description = "Repeat caller Lambda name."
  value       = module.lambda.function_name
}

output "ctr_stream_arn" {
  description = "Kinesis stream ARN for contact trace records."
  value       = aws_kinesis_stream.this["ctr"].arn
}

output "agent_events_stream_arn" {
  description = "Kinesis stream ARN for agent events."
  value       = aws_kinesis_stream.this["agent_events"].arn
}

output "glue_database_name" {
  description = "Glue database name."
  value       = aws_glue_catalog_database.this.name
}

output "athena_workgroup_name" {
  description = "Athena workgroup name."
  value       = aws_athena_workgroup.this.name
}

output "lake_bucket_id" {
  description = "Data lake bucket name."
  value       = module.lake_bucket.bucket_id
}

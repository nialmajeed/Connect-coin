output "main_flow_id" {
  description = "Main contact flow ID."
  value       = aws_connect_contact_flow.main.contact_flow_id
}

output "main_flow_arn" {
  description = "Main contact flow ARN."
  value       = aws_connect_contact_flow.main.arn
}

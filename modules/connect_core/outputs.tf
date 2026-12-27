output "instance_id" {
  description = "Connect instance ID."
  value       = aws_connect_instance.this.id
}

output "instance_arn" {
  description = "Connect instance ARN."
  value       = aws_connect_instance.this.arn
}

output "hours_of_operation_id" {
  description = "Business hours ID."
  value       = aws_connect_hours_of_operation.business.hours_of_operation_id
}

output "general_queue_arn" {
  description = "General queue ARN."
  value       = aws_connect_queue.general.arn
}

output "escalation_queue_arn" {
  description = "Escalation queue ARN."
  value       = aws_connect_queue.escalation.arn
}

output "phone_number_id" {
  description = "Claimed phone number ID."
  value       = aws_connect_phone_number.main.id
}

output "phone_number" {
  description = "Claimed phone number."
  value       = aws_connect_phone_number.main.phone_number
}

output "sample_user_passwords" {
  description = "Initial passwords for sample users, by user key."
  value       = { for k, v in random_password.user : k => v.result }
  sensitive   = true
}

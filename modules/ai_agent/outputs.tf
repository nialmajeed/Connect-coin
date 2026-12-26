output "assistant_arn" {
  description = "Amazon Q in Connect assistant ARN."
  value       = aws_cloudformation_stack.ai_agent.outputs["AssistantArn"]
}

output "menu_bot_alias_arn" {
  description = "Lex alias ARN of the IVR menu bot."
  value       = aws_cloudformation_stack.ai_agent.outputs["MenuBotAliasArn"]
}

output "ai_bot_alias_arn" {
  description = "Lex alias ARN of the AI agent bot."
  value       = aws_cloudformation_stack.ai_agent.outputs["AiBotAliasArn"]
}

output "knowledge_base_bucket" {
  description = "Knowledge base bucket name."
  value       = module.kb_bucket.bucket_id
}

variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "account_id" {
  type        = string
  description = "AWS account ID, used to scope Lambda invoke permissions."
}

variable "instance_id" {
  type        = string
  description = "Connect instance ID."
}

variable "instance_arn" {
  type        = string
  description = "Connect instance ARN."
}

variable "hours_of_operation_id" {
  type        = string
  description = "Business hours ID used by the in-hours check."
}

variable "phone_number_id" {
  type        = string
  description = "ID of the claimed phone number that starts the main flow."
}

variable "escalation_phone_number" {
  type        = string
  description = "E.164 number that escalated calls are transferred to."
  sensitive   = true
}

variable "announcement_reader_arn" {
  type        = string
  description = "Announcement reader Lambda ARN."
}

variable "announcement_reader_function_name" {
  type        = string
  description = "Announcement reader Lambda name."
}

variable "repeat_caller_arn" {
  type        = string
  description = "Repeat caller Lambda ARN."
}

variable "repeat_caller_function_name" {
  type        = string
  description = "Repeat caller Lambda name."
}

variable "menu_bot_alias_arn" {
  type        = string
  description = "Lex V2 alias ARN of the IVR menu bot."
}

variable "ai_bot_alias_arn" {
  type        = string
  description = "Lex V2 alias ARN of the AI agent bot."
}

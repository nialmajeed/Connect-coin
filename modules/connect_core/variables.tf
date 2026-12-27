variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev. Also the Connect instance alias, so it must be globally unique."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for Connect storage."
}

variable "ctr_stream_arn" {
  type        = string
  description = "Kinesis stream ARN that receives contact trace records."
}

variable "agent_events_stream_arn" {
  type        = string
  description = "Kinesis stream ARN that receives agent events."
}

variable "escalation_phone_number" {
  type        = string
  description = "E.164 phone number that escalated calls are transferred to."
  sensitive   = true

  validation {
    condition     = can(regex("^\\+[1-9][0-9]{7,14}$", var.escalation_phone_number))
    error_message = "escalation_phone_number must be in E.164 format, for example +447700900123."
  }
}

variable "time_zone" {
  type        = string
  description = "IANA time zone for business hours."
  default     = "Europe/London"
}

variable "opening_hour" {
  type        = number
  description = "Opening hour (0-23), Monday to Friday."
  default     = 8
}

variable "closing_hour" {
  type        = number
  description = "Closing hour (0-23), Monday to Friday."
  default     = 17
}

variable "phone_country_code" {
  type        = string
  description = "ISO country code for the claimed phone number."
  default     = "GB"
}

variable "create_sample_users" {
  type        = bool
  description = "Create one sample user per security profile (intended for dev)."
  default     = false
}

variable "sample_user_email_pattern" {
  type        = string
  description = "Email pattern for sample users. {user} is replaced by the user key."
  default     = "{user}@example.com"
}

variable "force_destroy" {
  type        = bool
  description = "Allow deleting the storage bucket when it has objects. Use only in dev."
  default     = false
}

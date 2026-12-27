variable "org" {
  type        = string
  description = "Short organisation name used in resource names (lowercase letters and digits)."
  default     = "coinco"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,15}$", var.org))
    error_message = "org must be 2-16 lowercase letters or digits and start with a letter."
  }
}

variable "environment" {
  type        = string
  description = "Environment name: dev or prod."

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "escalation_phone_number" {
  type        = string
  description = "E.164 phone number escalated calls are transferred to."
  sensitive   = true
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

variable "repeat_caller_window_seconds" {
  type        = number
  description = "Length of the repeat caller counting window in seconds."
  default     = 3600
}

variable "repeat_caller_max_calls" {
  type        = number
  description = "Calls inside the window that trigger a block."
  default     = 10
}

variable "repeat_caller_block_seconds" {
  type        = number
  description = "How long a repeat caller stays blocked, in seconds."
  default     = 3600
}

variable "create_sample_users" {
  type        = bool
  description = "Create one sample Connect user per security profile."
  default     = false
}

variable "force_destroy" {
  type        = bool
  description = "Allow Terraform to delete buckets that contain data. Use only in dev."
  default     = false
}

variable "deletion_protection" {
  type        = bool
  description = "Enable DynamoDB deletion protection."
  default     = false
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch log retention in days."
  default     = 90
}

variable "enable_api_access_logs" {
  type        = bool
  description = "Write API Gateway access logs. Needs the account-level API Gateway CloudWatch role."
  default     = false
}

variable "lake_formation_admin_arns" {
  type        = list(string)
  description = "IAM principals to set as Lake Formation administrators. Empty leaves account settings untouched."
  default     = []
}

variable "share_with_account_id" {
  type        = string
  description = "Account ID to share the data lake catalog with via Lake Formation and RAM. Empty disables sharing. (Follow-up: Q7)"
  default     = ""
}

variable "quicksight_principal_arn" {
  type        = string
  description = "ARN of the QuickSight user or group that owns dashboards. Empty skips QuickSight. (Follow-up: Q8)"
  default     = ""
}

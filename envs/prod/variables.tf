variable "region" {
  type        = string
  description = "AWS region. Confirm Amazon Connect and Amazon Q in Connect are available there."
  default     = "eu-west-2"
}

variable "org" {
  type        = string
  description = "Short organisation name used in resource names."
  default     = "coinco"
}

variable "owner" {
  type        = string
  description = "Owner tag value."
  default     = "unassigned"
}

variable "cost_centre" {
  type        = string
  description = "CostCentre tag value."
  default     = "unassigned"
}

variable "escalation_phone_number" {
  type        = string
  description = "E.164 number escalated calls are transferred to. Set in terraform.tfvars (git-ignored)."
  sensitive   = true
}

variable "repeat_caller_window_seconds" {
  type        = number
  description = "Repeat caller counting window in seconds."
  default     = 3600
}

variable "repeat_caller_max_calls" {
  type        = number
  description = "Calls inside the window that trigger a block."
  default     = 10
}

variable "repeat_caller_block_seconds" {
  type        = number
  description = "Block duration in seconds."
  default     = 3600
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch log retention in days."
  default     = 90
}

variable "enable_api_access_logs" {
  type        = bool
  description = "Write API Gateway access logs (needs the account-level API Gateway CloudWatch role)."
  default     = false
}

variable "lake_formation_admin_arns" {
  type        = list(string)
  description = "Lake Formation administrators. Empty leaves account settings untouched."
  default     = []
}

variable "share_with_account_id" {
  type        = string
  description = "Account to share the data lake with. Empty disables sharing. FOLLOW-UP (Q7)."
  default     = ""
}

variable "quicksight_principal_arn" {
  type        = string
  description = "QuickSight owner user or group ARN. Empty skips QuickSight. FOLLOW-UP (Q8)."
  default     = ""
}

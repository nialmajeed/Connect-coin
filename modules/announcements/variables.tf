variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for the table and log groups."
}

variable "stage_name" {
  type        = string
  description = "API Gateway stage name."
  default     = "v1"
}

variable "throttle_rate_limit" {
  type        = number
  description = "API steady-state requests per second."
  default     = 5
}

variable "throttle_burst_limit" {
  type        = number
  description = "API burst requests."
  default     = 10
}

variable "daily_quota" {
  type        = number
  description = "Maximum API requests per day for the API key."
  default     = 1000
}

variable "enable_api_access_logs" {
  type        = bool
  description = "Write API Gateway access logs. Needs the account-level API Gateway CloudWatch role to be configured."
  default     = false
}

variable "admin_reserved_concurrency" {
  type        = number
  description = "Reserved concurrency for the admin Lambda. -1 means unreserved."
  default     = -1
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

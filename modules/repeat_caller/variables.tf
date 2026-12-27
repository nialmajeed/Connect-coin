variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for the table and log group."
}

variable "window_seconds" {
  type        = number
  description = "Length of the counting window in seconds."
  default     = 3600
}

variable "max_calls" {
  type        = number
  description = "Number of calls inside the window that triggers a block."
  default     = 10
}

variable "block_seconds" {
  type        = number
  description = "How long a number stays blocked, in seconds."
  default     = 3600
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

variable "reserved_concurrency" {
  type        = number
  description = "Reserved concurrency for the Lambda. -1 means unreserved."
  default     = -1
}

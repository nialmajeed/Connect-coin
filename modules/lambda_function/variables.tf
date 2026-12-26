variable "function_name" {
  type        = string
  description = "Lambda function name."
}

variable "description" {
  type        = string
  description = "Function description."
  default     = ""
}

variable "source_dir" {
  type        = string
  description = "Directory containing the function source."
}

variable "handler" {
  type        = string
  description = "Handler, for example handler.lambda_handler."
  default     = "handler.lambda_handler"
}

variable "environment" {
  type        = map(string)
  description = "Environment variables. Do not put secrets here."
  default     = {}
}

variable "policy_json" {
  type        = string
  description = "Least-privilege IAM policy JSON for the function role."
  default     = null
}

variable "timeout" {
  type        = number
  description = "Timeout in seconds."
  default     = 8
}

variable "memory_size" {
  type        = number
  description = "Memory in MB."
  default     = 128
}

variable "reserved_concurrency" {
  type        = number
  description = "Reserved concurrent executions. -1 means unreserved."
  default     = -1
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch log retention in days."
  default     = 90
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN used to encrypt the log group."
}

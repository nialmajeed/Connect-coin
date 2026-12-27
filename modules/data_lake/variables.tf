variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for buckets, streams, secrets and logs."
}

variable "repeat_caller_table_name" {
  type        = string
  description = "Name of the repeat caller DynamoDB table to stream into the lake."
}

variable "force_destroy" {
  type        = bool
  description = "Allow deleting buckets that contain data. Use only in dev."
  default     = false
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch log retention in days."
  default     = 90
}

variable "athena_scan_limit_bytes" {
  type        = number
  description = "Maximum bytes a single Athena query may scan."
  default     = 10737418240
}

variable "lake_formation_admin_arns" {
  type        = list(string)
  description = "IAM principals to set as Lake Formation administrators. Empty leaves account settings untouched."
  default     = []
}

variable "share_with_account_id" {
  type        = string
  description = "AWS account ID to share the data lake catalog with (via Lake Formation and AWS RAM). Empty disables sharing."
  default     = ""

  validation {
    condition     = var.share_with_account_id == "" || can(regex("^[0-9]{12}$", var.share_with_account_id))
    error_message = "share_with_account_id must be empty or a 12-digit AWS account ID."
  }
}

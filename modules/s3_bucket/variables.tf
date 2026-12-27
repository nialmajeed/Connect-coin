variable "bucket_name" {
  type        = string
  description = "Globally unique bucket name."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for default encryption. Null uses SSE-S3 (AES256)."
  default     = null
}

variable "force_destroy" {
  type        = bool
  description = "Allow Terraform to delete the bucket even if it has objects. Use only in dev."
  default     = false
}

variable "expiration_days" {
  type        = number
  description = "Expire current objects after this many days. Null keeps objects forever."
  default     = null
}

variable "extra_policy_json" {
  type        = string
  description = "Additional bucket policy JSON merged with the TLS-only deny statement."
  default     = null
}

variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "connect_instance_arn" {
  type        = string
  description = "ARN of the Connect instance to attach the assistant to."
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN used by the AppIntegrations data integration."
}

variable "first_sync_from" {
  type        = string
  description = "ISO 8601 timestamp for the first knowledge base sync. Must be in the past or near future."
  default     = "2025-01-01T00:00:00Z"
}

variable "force_destroy" {
  type        = bool
  description = "Allow deleting the knowledge base bucket when it has objects. Use only in dev."
  default     = false
}

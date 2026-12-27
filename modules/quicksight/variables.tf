variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "principal_arn" {
  type        = string
  description = "ARN of the QuickSight user or group that owns the data source, datasets and dashboard."
}

variable "glue_database_name" {
  type        = string
  description = "Glue database that holds the contact centre tables."
}

variable "athena_workgroup_name" {
  type        = string
  description = "Athena workgroup QuickSight queries through."
}

variable "name_prefix" {
  type        = string
  description = "Resource name prefix, for example coinco-dev."
}

variable "deletion_window_in_days" {
  type        = number
  description = "Days before a deleted key is removed (7 to 30)."
  default     = 30
}

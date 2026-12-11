variable "bucket_name" {
  type = string
}

variable "retention_days" {
  type = number
}

variable "force_destroy" {
  description = "Allow deletion of archived objects only with explicit operator authorization"
  type        = bool
  default     = false
}

variable "aws_region" {
  description = "AWS region the stack is deployed to."
  type        = string
}

variable "env" {
  description = "Deployment environment: dev, qa or prod."
  type        = string
}

variable "project_name" {
  description = "Short project identifier used in tags."
  type        = string
}

variable "catalog_service_name" {
  description = "Service-name part identifying the Glue catalog (<region>-<env>-<name>)."
  type        = string
  default     = "attendance"
}

variable "database_service_name" {
  description = "Glue database name; deliberately NOT env-prefixed (catalog carries the env scope)."
  type        = string
  default     = "attendance-system"
}

variable "table_service_name" {
  description = "Glue table name; deliberately NOT env-prefixed (catalog carries the env scope)."
  type        = string
  default     = "attendance-status"
}

variable "data_bucket_name" {
  description = "Bucket holding the Glue job output exposed by the table."
  type        = string
}

variable "output_data_prefix" {
  description = "Prefix under which the Glue job writes output (table location root)."
  type        = string
  default     = "attendance/output/"
}

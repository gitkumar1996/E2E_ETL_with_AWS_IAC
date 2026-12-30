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

variable "data_bucket_name" {
  description = "Name of the workload data bucket (<region>-<env>-<service_name>)."
  type        = string
}

variable "glue_artifact_key" {
  description = "S3 key under which CI publishes the zipped Glue job scripts."
  type        = string
  default     = "artefacts/glue/attendance-calculation-glue-etl-001.zip"
}

variable "raw_data_prefix" {
  description = "Prefix under which the ingestion Lambda lands dated input partitions."
  type        = string
  default     = "attendance/raw/"
}

variable "output_data_prefix" {
  description = "Prefix under which the Glue job writes processed attendance output."
  type        = string
  default     = "attendance/processed/"
}

variable "versioning_enabled" {
  description = "Keep object versions in the workload bucket."
  type        = bool
  default     = true
}

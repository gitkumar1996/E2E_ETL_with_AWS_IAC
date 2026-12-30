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

variable "glue_etl_service_name" {
  description = "Service-name part of the attendance Glue job (<region>-<env>-<name>)."
  type        = string
  default     = "attendance-calculation-glue-etl-001"
}

variable "glue_etl_role_arn" {
  description = "Execution role ARN for the Glue job."
  type        = string
}

variable "data_bucket_name" {
  description = "Workload data bucket holding raw input, artefacts and output."
  type        = string
}

variable "glue_artifact_key" {
  description = "S3 key of the zipped Glue scripts (extra-py-files)."
  type        = string
}

variable "source_dir" {
  description = "Directory containing the Glue job scripts (app.py + packages)."
  type        = string
}

variable "glue_version" {
  description = "Glue version for the job."
  type        = string
  default     = "4.0"
}

variable "worker_type" {
  description = "Worker type for the Glue job."
  type        = string
  default     = "G.1X"
}

variable "number_of_workers" {
  description = "Number of Glue workers."
  type        = number
  default     = 2
}

variable "max_retries" {
  description = "Job run retries on failure."
  type        = number
  default     = 1
}

variable "job_timeout_minutes" {
  description = "Job run timeout in minutes."
  type        = number
  default     = 60
}

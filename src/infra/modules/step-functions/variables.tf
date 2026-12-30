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

variable "orchestration_service_name" {
  description = "Service-name part of the orchestration state machine (<region>-<env>-<name>)."
  type        = string
  default     = "etl-orchestration-001"
}

variable "orchestration_role_arn" {
  description = "Execution role ARN for the state machine."
  type        = string
}

variable "ingestion_lambda_function_arn" {
  description = "ARN of the ingestion Lambda invoked by every branch."
  type        = string
}

variable "glue_job_name" {
  description = "Name of the Glue job run synchronously after ingestion."
  type        = string
}

variable "glue_artifact_zip_s3_uri" {
  description = "S3 URI of the Glue scripts zip, passed as --extra-py-files per run."
  type        = string
}

variable "data_bucket_name" {
  description = "Workload bucket receiving the ingested CSVs."
  type        = string
}

variable "raw_data_prefix" {
  description = "Prefix passed to the ingestion Lambda; it appends dt=<date>/ itself."
  type        = string
}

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

variable "ingestion_lambda_service_name" {
  description = "Service-name part of the ingestion Lambda function (<region>-<env>-<name>)."
  type        = string
  default     = "data-ingestion-lambda-001"
}

variable "ingestion_lambda_role_arn" {
  description = "Execution role ARN for the ingestion Lambda."
  type        = string
}

variable "source_dir" {
  description = "Directory containing the ingestion Lambda source code."
  type        = string
}

variable "runtime" {
  description = "Lambda runtime for the ingestion function."
  type        = string
  default     = "python3.12"
}

variable "handler" {
  description = "Lambda entrypoint (module.function)."
  type        = string
  default     = "app.lambda_handler"
}

variable "timeout" {
  description = "Function timeout in seconds."
  type        = number
  default     = 120
}

variable "memory_size" {
  description = "Function memory in MB."
  type        = number
  default     = 128
}

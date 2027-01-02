# ---------------------------------------------------------------------------
# Root input variables.
# Values flow in from GitHub Actions (repository variables / workflow inputs)
# on CI runs, and from defaults or -var overrides on the one-time local applies.
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region the stack is deployed to (e.g. ap-south-1)."
  type        = string
  default     = "ap-south-1"
}

variable "env" {
  description = "Deployment environment: dev, qa or prod."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "prod"], var.env)
    error_message = "env must be one of: dev, qa, prod."
  }
}

variable "account_id" {
  description = "AWS account ID. Falls back to the caller identity when unset."
  type        = string
  default     = null
}

variable "project_name" {
  description = "Short project identifier used in resource descriptions and tags."
  type        = string
  default     = "attendance-system"
}

variable "github_repository" {
  description = "GitHub repository (owner/name) trusted for OIDC federation."
  type        = string
  default     = "gitkumar1996/E2E_ETL_with_AWS_IAC"
}

variable "github_owner" {
  description = "GitHub account owner username."
  type        = string
  default     = "gitkumar1996"
}

variable "github_owner_id" {
  description = "GitHub account owner numeric ID (from OIDC token sub claim)."
  type        = string
  default     = "180855762"
}

variable "github_repo_name" {
  description = "GitHub repository name without owner prefix."
  type        = string
  default     = "E2E_ETL_with_AWS_IAC"
}

variable "github_repository_id" {
  description = "GitHub repository numeric ID (from OIDC token sub claim)."
  type        = string
  default     = "1516820204"
}

variable "github_actions_role_name" {
  description = "Service-name part of the CI deploy role (<region>-<env>-<name>)."
  type        = string
  default     = "github-actions-deploy-role"
}

variable "data_bucket_name" {
  description = "Workload data bucket (<region>-<env>-<service_name>), created out-of-band and imported into state."
  type        = string
  default     = "ap-south-1-dev-attendance-system-001"
}

variable "ingestion_lambda_service_name" {
  description = "Service-name part of the ingestion Lambda function and its IAM objects."
  type        = string
  default     = "data-ingestion-lambda-001"
}

variable "glue_etl_service_name" {
  description = "Service-name part of the attendance Glue job and its IAM objects."
  type        = string
  default     = "attendance-calculation-glue-etl-001"
}

variable "glue_artifact_key" {
  description = "S3 key of the zipped Glue job scripts inside the workload bucket."
  type        = string
  default     = "artefacts/glue/attendance-calculation-glue-etl-001.zip"
}

variable "glue_catalog_service_name" {
  description = "Service-name part identifying the Glue catalog (<region>-<env>-<name>)."
  type        = string
  default     = "attendance"
}

variable "glue_catalog_database_name" {
  description = "Glue database service name; the module appends -<env> to form the full database name."
  type        = string
  default     = "attendance-system"
}

variable "glue_catalog_table_name" {
  description = "Glue table name (not env-prefixed; catalog carries the env scope)."
  type        = string
  default     = "attendance-status"
}

variable "orchestration_service_name" {
  description = "Service-name part of the orchestration state machine and its IAM objects."
  type        = string
  default     = "etl-orchestration-001"
}

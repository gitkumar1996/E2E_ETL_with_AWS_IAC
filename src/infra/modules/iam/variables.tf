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

variable "account_id" {
  description = "AWS account ID used inside ARNs."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository (owner/name) trusted for OIDC federation."
  type        = string
}

variable "github_owner" {
  description = "GitHub account owner username (without numeric ID suffix)."
  type        = string
}

variable "github_owner_id" {
  description = "GitHub account owner numeric ID (visible in the OIDC token sub claim)."
  type        = string
}

variable "github_repo_name" {
  description = "GitHub repository name without owner prefix."
  type        = string
}

variable "github_repository_id" {
  description = "GitHub repository numeric ID (visible in the OIDC token sub claim)."
  type        = string
}

variable "github_actions_role_name" {
  description = "Service-name part of the CI deploy role (<region>-<env>-<name>)."
  type        = string
  default     = "github-actions-deploy-role"
}

variable "github_actions_allowed_branches" {
  description = "Branch refs whose workflow runs may assume the deploy role, alongside pull_request runs."
  type        = list(string)
  default     = ["refs/heads/main"]
}

variable "github_actions_extra_allowed_subjects" {
  description = "Extra OIDC sub values to trust, e.g. repo:owner/name:environment:dev."
  type        = list(string)
  default     = []
}

# --- Ingestion Lambda execution role --------------------------------------

variable "ingestion_lambda_service_name" {
  description = "Service-name part of the ingestion Lambda function (<region>-<env>-<name>)."
  type        = string
  default     = "data-ingestion-lambda-001"
}

variable "ingestion_lambda_role_name" {
  description = "Service-name part of the ingestion Lambda execution role."
  type        = string
  default     = "data-ingestion-lambda-001-role-01"
}

variable "ingestion_lambda_cloudwatch_policy_name" {
  description = "Service-name part of the Lambda CloudWatch logging policy."
  type        = string
  default     = "data-ingestion-lambda-001-cloudwatch-policy"
}

variable "ingestion_lambda_s3_policy_name" {
  description = "Service-name part of the Lambda S3 access policy."
  type        = string
  default     = "data-ingestion-lambda-001-s3-policy"
}

variable "data_bucket_name" {
  description = "Workload data bucket the ingestion Lambda writes to."
  type        = string
}

variable "data_bucket_arn" {
  description = "Workload data bucket ARN used in the Lambda S3 policy resources."
  type        = string
}

# --- Glue ETL service role --------------------------------------------------

variable "glue_etl_service_name" {
  description = "Service-name part of the attendance Glue job (<region>-<env>-<name>)."
  type        = string
  default     = "attendance-calculation-glue-etl-001"
}

variable "glue_etl_role_name" {
  description = "Service-name part of the Glue execution role."
  type        = string
  default     = "attendance-calculation-glue-etl-001-role-01"
}

# --- Step Functions orchestration role ---------------------------------------

variable "orchestration_service_name" {
  description = "Service-name part of the Step Functions orchestration state machine (<region>-<env>-<name>)."
  type        = string
  default     = "etl-orchestration-001"
}

variable "orchestration_role_name" {
  description = "Service-name part of the Step Functions execution role."
  type        = string
  default     = "etl-orchestration-001-role"
}

variable "orchestration_glue_policy_name" {
  description = "Service-name part of the Step Functions Glue integration policy."
  type        = string
  default     = "etl-orchestration-001-glue-policy"
}

variable "glue_etl_s3_policy_name" {
  description = "Service-name part of the Glue S3 access policy."
  type        = string
  default     = "attendance-calculation-glue-etl-001-s3-policy"
}

# ---------------------------------------------------------------------------
# Root outputs. Consumed by GitHub Actions job summaries and by engineers
# running `terraform output` after an apply.
# ---------------------------------------------------------------------------

output "account_id" {
  description = "AWS account ID the stack is deployed in."
  value       = local.account_id
}

output "aws_region" {
  description = "AWS region the stack is deployed in."
  value       = var.aws_region
}

output "github_actions_role_arn" {
  description = "Role that GitHub Actions workflows assume via OIDC."
  value       = module.iam.github_actions_role_arn
}

output "oidc_provider_arn" {
  description = "GitHub OIDC identity provider registered in this account."
  value       = module.iam.oidc_provider_arn
}

output "data_bucket_name" {
  description = "Workload data bucket name."
  value       = module.s3.data_bucket_name
}

output "data_bucket_arn" {
  description = "Workload data bucket ARN."
  value       = module.s3.data_bucket_arn
}

output "glue_artifact_s3_path" {
  description = "S3 location of the zipped Glue job scripts published by CI."
  value       = module.glue.glue_artifact_zip_s3_uri
}

output "glue_entry_script_s3_path" {
  description = "S3 location of the Glue job entrypoint script."
  value       = module.glue.glue_entry_script_s3_uri
}

output "glue_job_name" {
  description = "Name of the attendance calculation Glue job."
  value       = module.glue.glue_job_name
}

output "glue_job_arn" {
  description = "ARN of the attendance calculation Glue job."
  value       = module.glue.glue_job_arn
}

output "ingestion_lambda_function_name" {
  description = "Name of the ingestion Lambda function."
  value       = module.lambda.ingestion_lambda_function_name
}

output "ingestion_lambda_function_arn" {
  description = "ARN of the ingestion Lambda function."
  value       = module.lambda.ingestion_lambda_function_arn
}

output "ingestion_lambda_role_arn" {
  description = "ARN of the ingestion Lambda execution role."
  value       = module.iam.ingestion_lambda_execution_role_arn
}



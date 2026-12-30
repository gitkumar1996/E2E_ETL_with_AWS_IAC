output "github_actions_role_name" {
  description = "Name of the CI deploy role."
  value       = aws_iam_role.github_actions_deploy.name
}

output "github_actions_role_arn" {
  description = "ARN of the CI deploy role; consumed by workflows as role-to-assume."
  value       = aws_iam_role.github_actions_deploy.arn
}

output "oidc_provider_arn" {
  description = "GitHub OIDC identity provider ARN."
  value       = aws_iam_openid_connect_provider.github.arn
}

output "oidc_provider_url" {
  description = "GitHub OIDC provider URL."
  value       = aws_iam_openid_connect_provider.github.url
}

output "ingestion_lambda_execution_role_arn" {
  description = "ARN of the ingestion Lambda execution role."
  value       = aws_iam_role.ingestion_lambda_execution.arn
}

output "ingestion_lambda_execution_role_name" {
  description = "Name of the ingestion Lambda execution role."
  value       = aws_iam_role.ingestion_lambda_execution.name
}

output "ingestion_lambda_cloudwatch_policy_arn" {
  description = "ARN of the ingestion Lambda CloudWatch managed policy."
  value       = aws_iam_policy.ingestion_lambda_cloudwatch.arn
}

output "ingestion_lambda_s3_policy_arn" {
  description = "ARN of the ingestion Lambda S3 managed policy."
  value       = aws_iam_policy.ingestion_lambda_s3.arn
}

output "glue_etl_execution_role_arn" {
  description = "ARN of the Glue ETL execution role."
  value       = aws_iam_role.glue_etl_execution.arn
}

output "glue_etl_execution_role_name" {
  description = "Name of the Glue ETL execution role."
  value       = aws_iam_role.glue_etl_execution.name
}

output "glue_etl_s3_policy_arn" {
  description = "ARN of the Glue ETL S3 managed policy."
  value       = aws_iam_policy.glue_etl_s3.arn
}

output "orchestration_execution_role_arn" {
  description = "ARN of the Step Functions orchestration execution role."
  value       = aws_iam_role.orchestration_execution.arn
}

output "orchestration_execution_role_name" {
  description = "Name of the Step Functions orchestration execution role."
  value       = aws_iam_role.orchestration_execution.name
}

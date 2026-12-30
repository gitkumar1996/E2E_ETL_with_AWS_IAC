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

output "ingestion_lambda_function_name" {
  description = "Name of the ingestion Lambda function."
  value       = aws_lambda_function.ingestion.function_name
}

output "ingestion_lambda_function_arn" {
  description = "ARN of the ingestion Lambda function."
  value       = aws_lambda_function.ingestion.arn
}

output "ingestion_lambda_invoke_arn" {
  description = "Invoke ARN of the ingestion Lambda, for Step Functions wiring."
  value       = aws_lambda_function.ingestion.invoke_arn
}

output "ingestion_lambda_artifact_path" {
  description = "Local path of the archive_file-built zip for the ingestion Lambda."
  value       = data.archive_file.ingestion_lambda.output_path
}

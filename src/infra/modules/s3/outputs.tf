output "data_bucket_name" {
  description = "Workload data bucket name."
  value       = aws_s3_bucket.data.id
}

output "data_bucket_arn" {
  description = "Workload data bucket ARN."
  value       = aws_s3_bucket.data.arn
}

output "glue_artifact_s3_path" {
  description = "S3 location of the zipped Glue job scripts published by CI."
  value       = "s3://${aws_s3_bucket.data.id}/${var.glue_artifact_key}"
}

output "raw_data_prefix" {
  description = "Prefix holding dated raw input partitions."
  value       = var.raw_data_prefix
}

output "output_data_prefix" {
  description = "Prefix holding processed attendance output."
  value       = var.output_data_prefix
}

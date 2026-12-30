output "glue_job_name" {
  description = "Name of the attendance calculation Glue job."
  value       = aws_glue_job.attendance_calculation.name
}

output "glue_job_arn" {
  description = "ARN of the attendance calculation Glue job."
  value       = aws_glue_job.attendance_calculation.arn
}

output "glue_artifact_zip_s3_uri" {
  description = "S3 URI of the zipped Glue scripts (extra-py-files)."
  value       = local.artifact_zip_s3_uri
}

output "glue_entry_script_s3_uri" {
  description = "S3 URI of the Glue job entrypoint script."
  value       = local.script_s3_uri
}

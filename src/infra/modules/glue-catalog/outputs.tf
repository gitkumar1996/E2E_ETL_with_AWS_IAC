output "catalog_name" {
  description = "Catalog identity carrying the environment scope."
  value       = local.catalog_name
}

output "database_name" {
  description = "Glue database holding the attendance output table."
  value       = aws_glue_catalog_database.attendance.name
}

output "table_name" {
  description = "Glue table exposing the processed attendance output."
  value       = aws_glue_catalog_table.attendance_status.name
}

output "table_arn" {
  description = "ARN of the attendance status Glue table."
  value       = aws_glue_catalog_table.attendance_status.arn
}

output "table_location" {
  description = "S3 location the Glue table reads from."
  value       = local.table_location
}

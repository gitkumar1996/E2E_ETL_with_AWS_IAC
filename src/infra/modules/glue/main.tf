# ---------------------------------------------------------------------------
# Attendance calculation Glue ETL job.
#
# Script layout on S3 (same workload bucket as everything else):
#   artefacts/glue/<service-name>.zip      zip of src/code/glue/scripts
#                                           (passed via --extra-py-files, so
#                                            transformations/ and utils/ import
#                                            from zipimport)
#   artefacts/glue/<service-name>/app.py    entrypoint referenced by
#                                           ScriptLocation (Glue requires a
#                                           .py file there, not a zip)
#
# Job parameters: --bucket-name feeds getResolvedOptions in app.py and drives
# both the raw input partitions and the processed output path.
# ---------------------------------------------------------------------------

locals {
  job_name = "${var.aws_region}-${var.env}-${var.glue_etl_service_name}"

  artifact_zip_s3_uri = "s3://${var.data_bucket_name}/${var.glue_artifact_key}"
  script_s3_key       = "${trimsuffix(var.glue_artifact_key, ".zip")}/app.py"
  script_s3_uri       = "s3://${var.data_bucket_name}/${local.script_s3_key}"

  artifact_dir = "${path.module}/../../build"
  artifact_zip = "${local.artifact_dir}/${local.job_name}.zip"
}

# Zip of the whole scripts tree; rebuilt whenever source changes.
data "archive_file" "glue_scripts" {
  type        = "zip"
  source_dir  = var.source_dir
  output_path = local.artifact_zip

  # Keep OS junk out of the published artefact.
  excludes = [".DS_Store"]
}

resource "aws_s3_object" "glue_scripts_zip" {
  bucket = var.data_bucket_name
  key    = var.glue_artifact_key

  source       = data.archive_file.glue_scripts.output_path
  content_type = "application/zip"

  # Bind the S3 etag to the zip's md5 so source edits surface as plan diffs;
  # `source` alone is a static path and never triggers an object update.
  etag = data.archive_file.glue_scripts.output_md5

  tags = {
    Name = "${local.job_name}-scripts-zip"
  }
}

resource "aws_s3_object" "glue_entry_script" {
  bucket = var.data_bucket_name
  key    = local.script_s3_key

  source       = "${var.source_dir}/app.py"
  content_type = "text/x-python"

  # Same rationale as the zip object: tie the etag to the local file digest.
  etag = filemd5("${var.source_dir}/app.py")

  tags = {
    Name = "${local.job_name}-entry-script"
  }
}

resource "aws_glue_job" "attendance_calculation" {
  name        = local.job_name
  role_arn    = var.glue_etl_role_arn
  description = "Calculates per-employee, per-date attendance status (${var.env})."

  glue_version      = var.glue_version
  worker_type       = var.worker_type
  number_of_workers = var.number_of_workers

  max_retries = var.max_retries
  timeout     = var.job_timeout_minutes

  command {
    name            = "glueetl"
    script_location = local.script_s3_uri
    python_version  = "3"
  }

  default_arguments = {
    "--extra-py-files"                   = local.artifact_zip_s3_uri
    "--bucket-name"                      = var.data_bucket_name
    "--job-language"                     = "python"
    "--enable-metrics"                   = ""
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-auto-scaling"              = "true"
  }

  tags = {
    Name = local.job_name
  }

  depends_on = [
    aws_s3_object.glue_scripts_zip,
    aws_s3_object.glue_entry_script,
  ]
}

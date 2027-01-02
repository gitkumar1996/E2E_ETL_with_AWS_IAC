# ---------------------------------------------------------------------------
# Ingestion Lambda: pulls a named CSV from GitHub and lands it in the
# workload bucket under attendance/raw/dt=<date>/ (see src/code/lambda).
#
# Packaging uses Terraform's built-in archive_file: the zip is built at plan
# time into <infra>/build/ (gitignored) and source_code_hash forces a
# redeploy whenever the source changes. CI later handles publish-time
# versioning; the function itself references the local archive.
# ---------------------------------------------------------------------------

locals {
  function_name = "${var.aws_region}-${var.env}-${var.ingestion_lambda_service_name}"

  # module dir = src/infra/modules/lambda -> src/infra/build
  artifact_dir = "${path.module}/../../build"
  artifact_zip = "${local.artifact_dir}/${local.function_name}.zip"
}

data "archive_file" "ingestion_lambda" {
  type        = "zip"
  source_dir  = var.source_dir
  output_path = local.artifact_zip
}

resource "aws_lambda_function" "ingestion" {
  function_name = local.function_name
  description   = "Pulls attendance input CSVs from GitHub into S3 (${var.env})."

  role        = var.ingestion_lambda_role_arn
  runtime     = var.runtime
  handler     = var.handler
  timeout     = var.timeout
  memory_size = var.memory_size

  filename         = data.archive_file.ingestion_lambda.output_path
  source_code_hash = data.archive_file.ingestion_lambda.output_base64sha256

  tags = {
    Name = local.function_name
  }
}

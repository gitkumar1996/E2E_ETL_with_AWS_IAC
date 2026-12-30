# ---------------------------------------------------------------------------
# Attendance ETL orchestration state machine.
#
# orchestration.json is a templatefile: function ARN, Glue job name, bucket
# and raw prefix are injected, so no literal account/region/bucket/job names
# live in the definition. The Glue step keeps the `.sync` integration
# resource, meaning the state machine only succeeds after the ETL run
# completes successfully and fails red if the job fails — it never goes green
# on mere invocation.
#
# Raw prefix contract: the state machine passes the bare raw prefix (e.g.
# attendance/raw/) and the ingestion Lambda itself appends dt=<today UTC>/,
# yielding attendance/raw/dt=YYYY-MM-DD/<file> keys.
# ---------------------------------------------------------------------------

locals {
  state_machine_name = "${var.aws_region}-${var.env}-${var.orchestration_service_name}"

  definition = templatefile("${path.module}/orchestration.json", {
    ingestion_lambda_function_arn = var.ingestion_lambda_function_arn
    glue_job_name                 = var.glue_job_name
    glue_artifact_zip_s3_uri      = var.glue_artifact_zip_s3_uri
    data_bucket_name              = var.data_bucket_name
    raw_data_prefix               = var.raw_data_prefix
  })
}

resource "aws_sfn_state_machine" "etl_orchestration" {
  name     = local.state_machine_name
  role_arn = var.orchestration_role_arn
  type     = "STANDARD"

  definition = local.definition

  tags = {
    Name = local.state_machine_name
  }
}

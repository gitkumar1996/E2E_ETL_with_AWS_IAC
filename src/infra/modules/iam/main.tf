# ---------------------------------------------------------------------------
# Service execution roles for the attendance ETL pipeline.
#
# GitHub Actions OIDC provider and deploy role are intentionally NOT managed
# here. They are bootstrapped once via src/bootstrap/setup_oidc.sh before
# the pipeline runs for the first time. Managing them in TF would require
# the pipeline to already be authenticated to create its own auth, creating
# a chicken-and-egg dependency.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Ingestion Lambda execution role and policies.
# Role/policy names carry the <region>-<env>- prefix because IAM names are
# unique account-wide and qa/prod states will define their own instances.
# ---------------------------------------------------------------------------

locals {
  ingestion_lambda_function_name = "${var.aws_region}-${var.env}-${var.ingestion_lambda_service_name}"

  ingestion_lambda_role_full_name         = "${var.aws_region}-${var.env}-${var.ingestion_lambda_role_name}"
  ingestion_lambda_cloudwatch_policy_name = "${var.aws_region}-${var.env}-${var.ingestion_lambda_cloudwatch_policy_name}"
  ingestion_lambda_s3_policy_name         = "${var.aws_region}-${var.env}-${var.ingestion_lambda_s3_policy_name}"

  glue_etl_role_full_name = "${var.aws_region}-${var.env}-${var.glue_etl_role_name}"
  glue_etl_s3_policy_name = "${var.aws_region}-${var.env}-${var.glue_etl_s3_policy_name}"

  glue_etl_job_arn          = "arn:aws:glue:${var.aws_region}:${var.account_id}:job/${var.aws_region}-${var.env}-${var.glue_etl_service_name}"
  orchestration_role_name   = "${var.aws_region}-${var.env}-${var.orchestration_role_name}"
  orchestration_glue_policy = "${var.aws_region}-${var.env}-${var.orchestration_glue_policy_name}"
}

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ingestion_lambda_execution" {
  name                 = local.ingestion_lambda_role_full_name
  description          = "Execution role for the attendance data ingestion Lambda (${var.env})."
  assume_role_policy   = data.aws_iam_policy_document.lambda_assume.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "ingestion_lambda_cloudwatch" {
  statement {
    sid     = "Statement1"
    effect  = "Allow"
    actions = ["logs:CreateLogGroup"]

    resources = ["arn:aws:logs:${var.aws_region}:${var.account_id}:*"]
  }

  statement {
    effect = "Allow"

    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]

    resources = [
      "arn:aws:logs:${var.aws_region}:${var.account_id}:log-group:/aws/lambda/${local.ingestion_lambda_function_name}:*",
    ]
  }
}

resource "aws_iam_policy" "ingestion_lambda_cloudwatch" {
  name        = local.ingestion_lambda_cloudwatch_policy_name
  description = "CloudWatch Logs access for the attendance ingestion Lambda (${var.env})."
  policy      = data.aws_iam_policy_document.ingestion_lambda_cloudwatch.json
}

resource "aws_iam_role_policy_attachment" "ingestion_lambda_cloudwatch" {
  role       = aws_iam_role.ingestion_lambda_execution.name
  policy_arn = aws_iam_policy.ingestion_lambda_cloudwatch.arn
}

data "aws_iam_policy_document" "ingestion_lambda_s3" {
  statement {
    sid    = "Statement1"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:ListBucket",
    ]

    resources = [
      var.data_bucket_arn,
      "${var.data_bucket_arn}/*",
    ]
  }
}

resource "aws_iam_policy" "ingestion_lambda_s3" {
  name        = local.ingestion_lambda_s3_policy_name
  description = "S3 access for the attendance ingestion Lambda (${var.env})."
  policy      = data.aws_iam_policy_document.ingestion_lambda_s3.json
}

resource "aws_iam_role_policy_attachment" "ingestion_lambda_s3" {
  role       = aws_iam_role.ingestion_lambda_execution.name
  policy_arn = aws_iam_policy.ingestion_lambda_s3.arn
}

# ---------------------------------------------------------------------------
# Glue ETL service role and policies.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "glue_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "glue_etl_execution" {
  name                 = local.glue_etl_role_full_name
  description          = "Execution role for the attendance calculation Glue ETL job (${var.env})."
  assume_role_policy   = data.aws_iam_policy_document.glue_assume.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "glue_etl_s3" {
  statement {
    sid    = "AllowGlueToReadWriteS3Objects"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
    ]

    resources = [
      "${var.data_bucket_arn}/*",
      var.data_bucket_arn,
    ]
  }
}

resource "aws_iam_policy" "glue_etl_s3" {
  name        = local.glue_etl_s3_policy_name
  description = "S3 access for the attendance calculation Glue ETL job (${var.env})."
  policy      = data.aws_iam_policy_document.glue_etl_s3.json
}

resource "aws_iam_role_policy_attachment" "glue_etl_s3" {
  role       = aws_iam_role.glue_etl_execution.name
  policy_arn = aws_iam_policy.glue_etl_s3.arn
}

resource "aws_iam_role_policy_attachment" "glue_etl_service" {
  role       = aws_iam_role.glue_etl_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_role_policy_attachment" "glue_etl_console" {
  role       = aws_iam_role.glue_etl_execution.name
  policy_arn = "arn:aws:iam::aws:policy/AWSGlueConsoleFullAccess"
}

# ---------------------------------------------------------------------------
# Step Functions orchestration execution role and policies.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "orchestration_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "orchestration_execution" {
  name                 = local.orchestration_role_name
  description          = "Execution role for the attendance ETL orchestration state machine (${var.env})."
  assume_role_policy   = data.aws_iam_policy_document.orchestration_assume.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "orchestration_lambda" {
  role       = aws_iam_role.orchestration_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaRole"
}

data "aws_iam_policy_document" "orchestration_glue" {
  statement {
    sid       = "Statement1"
    effect    = "Allow"
    actions   = ["glue:StartJobRun"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowSyncIntegrationPolling"
    effect = "Allow"

    actions = [
      "glue:GetJobRun",
      "glue:GetJobRuns",
      "glue:BatchStopJobRun",
    ]

    resources = [local.glue_etl_job_arn]
  }
}

resource "aws_iam_policy" "orchestration_glue" {
  name        = local.orchestration_glue_policy
  description = "Glue integration permissions for the attendance ETL orchestration state machine (${var.env})."
  policy      = data.aws_iam_policy_document.orchestration_glue.json
}

resource "aws_iam_role_policy_attachment" "orchestration_glue" {
  role       = aws_iam_role.orchestration_execution.name
  policy_arn = aws_iam_policy.orchestration_glue.arn
}

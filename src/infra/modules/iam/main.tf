# ---------------------------------------------------------------------------
# GitHub OIDC federation and the CI deploy role.
#
# Terraform itself creates these resources on a one-time local apply (the
# pipeline cannot assume a role that does not exist yet). After that, the
# pipeline owns them through state like every other resource.
#
# Service execution roles (Lambda, Glue, Step Functions) will be added to
# this module as the respective services are built.
# ---------------------------------------------------------------------------

locals {
  github_oidc_url = "https://token.actions.githubusercontent.com"

  github_actions_role_full_name = "${var.aws_region}-${var.env}-${var.github_actions_role_name}"

  github_actions_allowed_subjects = concat(
    [for branch in var.github_actions_allowed_branches : "repo:${var.github_repository}:ref:${branch}"],
    [
      "repo:${var.github_repository}:pull_request",
      "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo_name}@${var.github_repository_id}:pull_request",
      "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo_name}@${var.github_repository_id}:ref:refs/heads/main",
    ],
    var.github_actions_extra_allowed_subjects,
  )
}

# The provider registers GitHub Actions as a federated identity in this account.
# thumbprint_list is a placeholder (40 hex chars) by design: AWS validates the
# GitHub certificate chain against its trusted CA library, not this value.
resource "aws_iam_openid_connect_provider" "github" {
  url             = local.github_oidc_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["0000000000000000000000000000000000000000"]

  tags = {
    Name        = local.github_actions_role_full_name
    Description = "GitHub Actions OIDC provider for ${var.project_name}"
  }
}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_actions_allowed_subjects
    }
  }
}

# Deploy role assumed by the pipeline via OIDC. Broad permissions for now
# (Terraform manages IAM, Glue, Lambda, Step Functions, EventBridge, S3 and
# the catalog); tighten once the resource set stabilises.
resource "aws_iam_role" "github_actions_deploy" {
  name                 = local.github_actions_role_full_name
  description          = "CI deploy role for ${var.project_name} (${var.env}), federated via GitHub OIDC."
  assume_role_policy   = data.aws_iam_policy_document.github_actions_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "github_actions_admin" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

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
    sid    = "Statement1"
    effect = "Allow"

    actions   = ["logs:CreateLogGroup"]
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

# Managed (customer-managed) policies, attached to the role, so they remain
# reusable standalone objects rather than role-owned inline documents.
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

locals {
  glue_etl_role_full_name = "${var.aws_region}-${var.env}-${var.glue_etl_role_name}"
  glue_etl_s3_policy_name = "${var.aws_region}-${var.env}-${var.glue_etl_s3_policy_name}"

  glue_etl_job_arn          = "arn:aws:glue:${var.aws_region}:${var.account_id}:job/${var.aws_region}-${var.env}-${var.glue_etl_service_name}"
  orchestration_role_name   = "${var.aws_region}-${var.env}-${var.orchestration_role_name}"
  orchestration_glue_policy = "${var.aws_region}-${var.env}-${var.orchestration_glue_policy_name}"
}

# ---------------------------------------------------------------------------
# Glue ETL service role and policies.
# Trust is glue.amazonaws.com; permissions come from the user-supplied S3
# managed policy plus the AWS-managed AWSGlueServiceRole and
# AWSGlueConsoleFullAccess policies.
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
# Trust states.amazonaws.com. Lambda invocation comes from the AWS-managed
# AWSLambdaRole policy (lambda:InvokeFunction). Glue integration comes from a
# managed policy holding the user-supplied StartJobRun statement verbatim
# plus the polling actions the .sync integration pattern requires
# (GetJobRun/GetJobRuns/BatchStopJobRun), so the state machine waits for the
# ETL outcome instead of going green on invocation alone.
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
    sid    = "Statement1"
    effect = "Allow"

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

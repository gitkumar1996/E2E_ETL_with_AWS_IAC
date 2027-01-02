# ---------------------------------------------------------------------------
# Root module: only module calls live here. One module per AWS service,
# each implementing variables.tf / main.tf / outputs.tf in modules/<service>/.
# Naming convention for every resource instance: <region>-<env>-<service_name>.
# ---------------------------------------------------------------------------

module "iam" {
  source = "./modules/iam"

  aws_region               = var.aws_region
  env                      = var.env
  project_name             = var.project_name
  account_id               = local.account_id
  github_repository        = var.github_repository
  github_owner             = var.github_owner
  github_owner_id          = var.github_owner_id
  github_repo_name         = var.github_repo_name
  github_repository_id     = var.github_repository_id
  github_actions_role_name = var.github_actions_role_name

  ingestion_lambda_service_name           = var.ingestion_lambda_service_name
  ingestion_lambda_role_name              = "data-ingestion-lambda-001-role-01"
  ingestion_lambda_cloudwatch_policy_name = "data-ingestion-lambda-001-cloudwatch-policy"
  ingestion_lambda_s3_policy_name         = "data-ingestion-lambda-001-s3-policy"
  data_bucket_name                        = module.s3.data_bucket_name
  data_bucket_arn                         = module.s3.data_bucket_arn

  glue_etl_service_name   = var.glue_etl_service_name
  glue_etl_role_name      = "attendance-calculation-glue-etl-001-role-01"
  glue_etl_s3_policy_name = "attendance-calculation-glue-etl-001-s3-policy"

  orchestration_service_name     = var.orchestration_service_name
  orchestration_role_name        = "etl-orchestration-001-role"
  orchestration_glue_policy_name = "etl-orchestration-001-glue-policy"
}

module "s3" {
  source = "./modules/s3"

  aws_region       = var.aws_region
  env              = var.env
  project_name     = var.project_name
  data_bucket_name = var.data_bucket_name
}

module "lambda" {
  source = "./modules/lambda"

  aws_region                    = var.aws_region
  env                           = var.env
  project_name                  = var.project_name
  ingestion_lambda_service_name = var.ingestion_lambda_service_name
  ingestion_lambda_role_arn     = module.iam.ingestion_lambda_execution_role_arn
  source_dir                    = "${path.module}/../code/lambda/ingestion"
  timeout                       = 120
}

module "glue" {
  source = "./modules/glue"

  aws_region            = var.aws_region
  env                   = var.env
  project_name          = var.project_name
  glue_etl_service_name = var.glue_etl_service_name
  glue_etl_role_arn     = module.iam.glue_etl_execution_role_arn
  data_bucket_name      = module.s3.data_bucket_name
  glue_artifact_key     = var.glue_artifact_key
  source_dir            = "${path.module}/../code/glue/scripts"
}

module "glue_catalog" {
  source = "./modules/glue-catalog"

  aws_region            = var.aws_region
  env                   = var.env
  project_name          = var.project_name
  catalog_service_name  = var.glue_catalog_service_name
  database_service_name = var.glue_catalog_database_name
  table_service_name    = var.glue_catalog_table_name
  data_bucket_name      = module.s3.data_bucket_name
  output_data_prefix    = module.s3.output_data_prefix
}

module "step_functions" {
  source = "./modules/step-functions"

  aws_region                    = var.aws_region
  env                           = var.env
  project_name                  = var.project_name
  orchestration_service_name    = var.orchestration_service_name
  orchestration_role_arn        = module.iam.orchestration_execution_role_arn
  ingestion_lambda_function_arn = module.lambda.ingestion_lambda_function_arn
  glue_job_name                 = module.glue.glue_job_name
  glue_artifact_zip_s3_uri      = module.glue.glue_artifact_zip_s3_uri
  data_bucket_name              = module.s3.data_bucket_name
  raw_data_prefix               = module.s3.raw_data_prefix
}

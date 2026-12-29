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
  github_actions_role_name = var.github_actions_role_name
}

module "s3" {
  source = "./modules/s3"

  aws_region       = var.aws_region
  env              = var.env
  project_name     = var.project_name
  data_bucket_name = var.data_bucket_name
}

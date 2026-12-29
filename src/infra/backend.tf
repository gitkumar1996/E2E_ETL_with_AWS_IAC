# ---------------------------------------------------------------------------
# Remote state lives in the dedicated state bucket:
#   s3://ap-south-1-dev-attendance-system-tf-001/infra/terraform/<env>/terraform.tfstate
#
# Partial configuration on purpose: bucket / key / region are supplied at
# init time via -backend-config (both in CI and for local one-time applies),
# so the same code serves dev, qa and prod state files.
# ---------------------------------------------------------------------------
terraform {
  backend "s3" {
    encrypt = true
  }
}

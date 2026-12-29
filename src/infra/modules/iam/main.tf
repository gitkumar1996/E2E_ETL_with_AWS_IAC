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
    ["repo:${var.github_repository}:pull_request"],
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

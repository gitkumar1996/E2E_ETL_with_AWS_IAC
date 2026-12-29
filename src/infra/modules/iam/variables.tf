variable "aws_region" {
  description = "AWS region the stack is deployed to."
  type        = string
}

variable "env" {
  description = "Deployment environment: dev, qa or prod."
  type        = string
}

variable "project_name" {
  description = "Short project identifier used in tags."
  type        = string
}

variable "account_id" {
  description = "AWS account ID used inside ARNs."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository (owner/name) trusted for OIDC federation."
  type        = string
}

variable "github_actions_role_name" {
  description = "Service-name part of the CI deploy role (<region>-<env>-<name>)."
  type        = string
  default     = "github-actions-deploy-role"
}

variable "github_actions_allowed_branches" {
  description = "Branch refs whose workflow runs may assume the deploy role, alongside pull_request runs."
  type        = list(string)
  default     = ["refs/heads/main"]
}

variable "github_actions_extra_allowed_subjects" {
  description = "Extra OIDC sub values to trust, e.g. repo:owner/name:environment:dev."
  type        = list(string)
  default     = []
}

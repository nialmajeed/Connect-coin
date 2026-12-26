# GitHub Actions access to AWS through OpenID Connect (no long-lived keys).
# Enabled only when github_repository is set, for example "my-org/coin-connect".

variable "github_repository" {
  type        = string
  description = "GitHub repository (owner/name) allowed to assume the CI roles. Empty disables the CI roles."
  default     = ""

  validation {
    condition     = var.github_repository == "" || can(regex("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", var.github_repository))
    error_message = "github_repository must look like owner/name."
  }
}

variable "create_github_oidc_provider" {
  type        = bool
  description = "Create the GitHub OIDC provider. Set false if the account already has one."
  default     = true
}

variable "deploy_policy_arn" {
  type        = string
  description = "Managed policy attached to the apply roles. AdministratorAccess is the simple default; replace it with a scoped policy once the deployed services are settled."
  default     = "arn:aws:iam::aws:policy/AdministratorAccess"
}

locals {
  ci_enabled   = var.github_repository != ""
  oidc_url     = "token.actions.githubusercontent.com"
  oidc_arn     = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${local.oidc_url}"
  deploy_roles = local.ci_enabled ? toset(["dev", "prod"]) : toset([])
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = local.ci_enabled && var.create_github_oidc_provider ? 1 : 0
  url            = "https://${local.oidc_url}"
  client_id_list = ["sts.amazonaws.com"]
}

# Read-only role: pull request checks and the plan step on main.
data "aws_iam_policy_document" "plan_trust" {
  count = local.ci_enabled ? 1 : 0
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:sub"
      values = [
        "repo:${var.github_repository}:pull_request",
        "repo:${var.github_repository}:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "plan" {
  count                = local.ci_enabled ? 1 : 0
  name                 = "${var.org}-github-plan"
  assume_role_policy   = data.aws_iam_policy_document.plan_trust[0].json
  max_session_duration = 3600
  depends_on           = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  count      = local.ci_enabled ? 1 : 0
  role       = aws_iam_role.plan[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "plan_state" {
  count = local.ci_enabled ? 1 : 0
  statement {
    actions   = ["s3:GetObject", "s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.state.arn]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  count  = local.ci_enabled ? 1 : 0
  name   = "read-state"
  role   = aws_iam_role.plan[0].id
  policy = data.aws_iam_policy_document.plan_state[0].json
}

# Apply roles: one per environment, only usable from the matching GitHub environment,
# so the prod role is only reachable after the prod approval gate.
data "aws_iam_policy_document" "deploy_trust" {
  for_each = local.deploy_roles
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:sub"
      values   = ["repo:${var.github_repository}:environment:${each.key}"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  for_each             = local.deploy_roles
  name                 = "${var.org}-github-deploy-${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.deploy_trust[each.key].json
  max_session_duration = 3600
  depends_on           = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy_attachment" "deploy" {
  for_each   = local.deploy_roles
  role       = aws_iam_role.deploy[each.key].name
  policy_arn = var.deploy_policy_arn
}

output "github_plan_role_arn" {
  description = "Set as the AWS_PLAN_ROLE_ARN repository variable."
  value       = local.ci_enabled ? aws_iam_role.plan[0].arn : null
}

output "github_deploy_role_arns" {
  description = "Set each as the AWS_DEPLOY_ROLE_ARN variable of the matching GitHub environment."
  value       = { for k, r in aws_iam_role.deploy : k => r.arn }
}

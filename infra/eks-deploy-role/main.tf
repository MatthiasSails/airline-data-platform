# Lets GitHub Actions deploy to the EKS cluster without a stored access key.
#
# How it works: for every workflow run GitHub issues a short-lived, signed OIDC token.
# AWS checks the signature against the OIDC provider registered below, checks the
# token's claims against the role's trust policy, and hands out temporary credentials
# for the role (sts:AssumeRoleWithWebIdentity). Nothing long-lived exists to leak.

data "aws_caller_identity" "current" {}

locals {
  github_oidc_host = "token.actions.githubusercontent.com"
  cluster_arn      = "arn:aws:eks:eu-central-1:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"
}

# Registers GitHub as an identity provider for this AWS account. One per account and
# URL — a second workflow or role later reuses this one.
# No thumbprint_list: AWS validates GitHub's certificate against its own trusted CA
# store for this provider, so a pinned thumbprint is no longer needed.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

# Trust policy: WHO may assume the role. Two claims must match exactly:
#   aud — the token was requested for AWS STS (set by aws-actions/configure-aws-credentials)
#   sub — the run comes from this repository AND from the main branch.
# A run from a pull request, another branch or a fork has a different sub and is refused.
# Caveat: a job that sets `environment:` gets sub = repo:<repo>:environment:<name>
# instead, and would be refused too — the workflow must not set one.
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:sub"
      values   = ["repo:${var.github_repository}:ref:${var.github_ref}"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name                 = "github-actions-eks-deploy"
  description          = "Assumed by GitHub Actions (main branch only) to deploy to EKS ${var.cluster_name}"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600

  tags = {
    purpose    = "eks-mvp"
    managed-by = "terraform"
  }
}

# Permission policy: WHAT the role may do in AWS. Only read the cluster's endpoint and
# CA certificate, which `aws eks update-kubeconfig` needs. Everything inside the
# cluster is granted separately by the EKS access entry, not by IAM.
data "aws_iam_policy_document" "describe_cluster" {
  statement {
    actions   = ["eks:DescribeCluster"]
    resources = [local.cluster_arn]
  }
}

resource "aws_iam_role_policy" "describe_cluster" {
  name   = "eks-describe-cluster"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.describe_cluster.json
}

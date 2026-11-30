# GitHub Actions deploys to EKS without a stored key: STS exchanges the run's OIDC token
# for temporary credentials of this role (sts:AssumeRoleWithWebIdentity).

data "aws_caller_identity" "current" {}

locals {
  github_oidc_host = "token.actions.githubusercontent.com"
  cluster_arn      = "arn:aws:eks:eu-central-1:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"
}

# GitHub as identity provider, one per account. No thumbprint_list: AWS checks GitHub's
# certificate against its own CA store.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

# Who may assume the role: aud must be sts.amazonaws.com and sub this repository's main
# branch. Pull requests, other branches, forks and jobs with an environment are refused.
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

# What the role may do in AWS: describe the cluster for aws eks update-kubeconfig.
# Rights inside the cluster come from the access entry in eks.tf.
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

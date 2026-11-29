# The ARN contains the account id. Marked sensitive so it is not echoed in plan/apply
# output; read it with `terraform output -raw role_arn` and pipe it straight into
# `gh secret set AWS_DEPLOY_ROLE_ARN`.
output "role_arn" {
  description = "ARN of the deploy role, for the GitHub secret AWS_DEPLOY_ROLE_ARN"
  value       = aws_iam_role.deploy.arn
  sensitive   = true
}

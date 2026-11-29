# Nothing here is private: the repository and cluster names are public anyway.
# The AWS account id is deliberately NOT a variable — it is read at plan time
# from aws_caller_identity, so it never appears in a tracked file.

variable "github_repository" {
  description = "GitHub repository (owner/name) whose workflows may assume the deploy role"
  type        = string
  default     = "MatthiasSails/airline-data-platform"
}

variable "github_ref" {
  description = "Git ref a workflow run must come from to assume the role"
  type        = string
  default     = "refs/heads/main"
}

variable "cluster_name" {
  description = "EKS cluster the role may deploy to"
  type        = string
  default     = "airline-hello"
}

variable "namespace" {
  description = "Kubernetes namespace the role may edit"
  type        = string
  default     = "default"
}

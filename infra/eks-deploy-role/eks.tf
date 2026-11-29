# What the role may do INSIDE the cluster. IAM only decides who gets AWS credentials;
# the Kubernetes API decides what those credentials may do there. An access entry is
# EKS's mapping from an IAM principal to Kubernetes permissions (the successor of the
# aws-auth ConfigMap).
#
# The cluster itself is created by eksctl (k8s/hello/cluster.yaml), not by Terraform,
# so it is referenced by name only. Deleting the cluster deletes this access entry
# with it; after a rebuild, `terraform apply` here recreates it.

resource "aws_eks_access_entry" "deploy" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.deploy.arn
  type          = "STANDARD"
}

# AmazonEKSEditPolicy ≈ Kubernetes' built-in `edit` role: create, update and delete
# workloads (Deployments, Services, ConfigMaps, Secrets …), but not RBAC, not
# namespaces, not cluster-scoped objects. Scoped to one namespace, so a compromised
# workflow cannot touch kube-system or external-secrets.
resource "aws_eks_access_policy_association" "deploy_edit" {
  cluster_name  = var.cluster_name
  principal_arn = aws_eks_access_entry.deploy.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

  access_scope {
    type       = "namespace"
    namespaces = [var.namespace]
  }
}

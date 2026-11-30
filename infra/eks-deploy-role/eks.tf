# What the role may do inside the cluster, through an EKS access entry. The cluster comes
# from eksctl and is referenced by name; deleting it deletes this entry, and up.sh
# recreates it.

resource "aws_eks_access_entry" "deploy" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.deploy.arn
  type          = "STANDARD"
}

# AmazonEKSEditPolicy, like Kubernetes' edit role: workloads, but no RBAC, namespaces or
# cluster-scoped objects; limited to the default namespace.
resource "aws_eks_access_policy_association" "deploy_edit" {
  cluster_name  = var.cluster_name
  principal_arn = aws_eks_access_entry.deploy.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

  access_scope {
    type       = "namespace"
    namespaces = [var.namespace]
  }
}

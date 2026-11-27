# Uses the default VPC (public subnets in every AZ). That keeps the lab cheap (no NAT gateway) and gives
# the nodes public IPs, which is what the NodePort-based access in this project relies on.
data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ---------- control plane ----------
data "aws_iam_policy_document" "eks_cluster_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eks_cluster" {
  name               = "${var.cluster_name}-eks-cluster"
  assume_role_policy = data.aws_iam_policy_document.eks_cluster_assume.json
}

resource "aws_iam_role_policy_attachment" "eks_cluster" {
  role       = aws_iam_role.eks_cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_eks_cluster" "this" {
  name     = var.cluster_name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.eks_cluster.arn

  vpc_config {
    subnet_ids              = data.aws_subnets.default.ids
    endpoint_public_access  = true
    endpoint_private_access = false
  }

  # IAM identities are mapped to Kubernetes permissions with "access entries" (no aws-auth ConfigMap).
  # The identity that runs `terraform apply` (you) becomes cluster admin automatically.
  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # Stay on standard support so the cluster is not silently moved to (more expensive) extended support.
  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [aws_iam_role_policy_attachment.eks_cluster]
}

# ---------- worker nodes ----------
data "aws_iam_policy_document" "eks_node_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eks_node" {
  name               = "${var.cluster_name}-eks-node"
  assume_role_policy = data.aws_iam_policy_document.eks_node_assume.json
}

# Worker policy (join the cluster), CNI policy (pod networking), ECR read-only (pull your images)
resource "aws_iam_role_policy_attachment" "eks_node" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
  ])

  role       = aws_iam_role.eks_node.name
  policy_arn = each.value
}

resource "aws_eks_node_group" "this" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = var.cluster_name
  node_role_arn   = aws_iam_role.eks_node.arn
  subnet_ids      = data.aws_subnets.default.ids

  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = [var.node_instance_type]
  disk_size      = var.node_disk_gb

  scaling_config {
    desired_size = var.node_count
    min_size     = var.node_count
    max_size     = var.node_count
  }

  depends_on = [aws_iam_role_policy_attachment.eks_node]
}

# ---------- network access to the NodePorts ----------
# Managed nodes (no custom launch template) use the cluster security group.
# 30000-32767 is the whole NodePort range: the app (31000, 31100), ArgoCD, Prometheus and Grafana.
# It is opened to YOUR IP only.
resource "aws_vpc_security_group_ingress_rule" "nodeports" {
  security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description       = "NodePort range from my IP"
  ip_protocol       = "tcp"
  from_port         = 30000
  to_port           = 32767
  cidr_ipv4         = var.my_ip_cidr
}

# ---------- let the Jenkins master run kubectl (no access keys needed) ----------
resource "aws_eks_access_entry" "jenkins_master" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_iam_role.jenkins_master.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "jenkins_master" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_iam_role.jenkins_master.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.jenkins_master]
}

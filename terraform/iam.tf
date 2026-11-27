data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

locals {
  ecr_repo_arns = [for r in aws_ecr_repository.app : r.arn]

  # Shared by both Jenkins machines: log in to ECR and push/pull the two app repositories
  ecr_push_statements = {
    token = {
      actions   = ["ecr:GetAuthorizationToken"]
      resources = ["*"]
    }
    push = {
      actions = [
        "ecr:BatchCheckLayerAvailability",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer",
        "ecr:DescribeRepositories",
        "ecr:DescribeImages",
      ]
      resources = local.ecr_repo_arns
    }
  }
}

# ---------- Jenkins WORKER: ECR push + describe instances (the Automations scripts look up a node IP) ----------
resource "aws_iam_role" "jenkins_worker" {
  name               = "wanderlust-jenkins-worker"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

data "aws_iam_policy_document" "jenkins_worker" {
  statement {
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }
  dynamic "statement" {
    for_each = local.ecr_push_statements
    content {
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}

resource "aws_iam_role_policy" "jenkins_worker" {
  name   = "wanderlust-jenkins-worker"
  role   = aws_iam_role.jenkins_worker.id
  policy = data.aws_iam_policy_document.jenkins_worker.json
}

resource "aws_iam_instance_profile" "jenkins_worker" {
  name = "wanderlust-jenkins-worker"
  role = aws_iam_role.jenkins_worker.name
}

# ---------- Jenkins MASTER: kubectl access (via EKS access entry) + ECR push for manual builds ----------
resource "aws_iam_role" "jenkins_master" {
  name               = "wanderlust-jenkins-master"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

data "aws_iam_policy_document" "jenkins_master" {
  statement {
    actions   = ["eks:DescribeCluster", "eks:ListClusters"]
    resources = ["*"]
  }
  statement {
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }
  dynamic "statement" {
    for_each = local.ecr_push_statements
    content {
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}

resource "aws_iam_role_policy" "jenkins_master" {
  name   = "wanderlust-jenkins-master"
  role   = aws_iam_role.jenkins_master.id
  policy = data.aws_iam_policy_document.jenkins_master.json
}

resource "aws_iam_instance_profile" "jenkins_master" {
  name = "wanderlust-jenkins-master"
  role = aws_iam_role.jenkins_master.name
}

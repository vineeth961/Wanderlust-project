output "jenkins_master_public_ip" {
  value = aws_instance.jenkins_master.public_ip
}

output "jenkins_master_private_ip" {
  value = aws_instance.jenkins_master.private_ip
}

output "jenkins_worker_public_ip" {
  value = aws_instance.jenkins_worker.public_ip
}

output "jenkins_worker_private_ip" {
  value = aws_instance.jenkins_worker.private_ip
}

output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "update_kubeconfig_command" {
  description = "Run this on the Jenkins master (or your laptop) to point kubectl at the cluster"
  value       = "aws eks update-kubeconfig --name ${aws_eks_cluster.this.name} --region ${var.aws_region}"
}

output "ecr_registry" {
  value = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
}

output "ecr_repositories" {
  value = { for k, r in aws_ecr_repository.app : k => r.repository_url }
}

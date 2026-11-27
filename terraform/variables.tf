variable "aws_region" {
  description = "AWS region where everything is created"
  type        = string
  default     = "ap-southeast-2"
}

variable "my_ip_cidr" {
  description = "Your public IP in CIDR form (e.g. 203.0.113.7/32). Only this address can reach SSH, Jenkins, SonarQube and the NodePorts."
  type        = string
}

variable "public_key_path" {
  description = "Path to the SSH PUBLIC key to install on the Jenkins machines"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

# ---- Jenkins machines
variable "instance_type" {
  description = "Instance type for the Jenkins master and worker"
  type        = string
  default     = "t3.large"
}

variable "root_volume_gb" {
  description = "Root volume size (GB) for the Jenkins machines"
  type        = number
  default     = 30
}

# ---- EKS
variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "wanderlust"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Use one that is in standard support (check the EKS version calendar)."
  type        = string
  default     = "1.35"
}

variable "node_instance_type" {
  description = "Instance type for the EKS worker nodes (2 vCPU / 8 GiB is enough)"
  type        = string
  default     = "t3.large"
}

variable "node_count" {
  description = "Number of EKS worker nodes"
  type        = number
  default     = 2
}

variable "node_disk_gb" {
  description = "Disk size (GB) of each EKS node"
  type        = number
  default     = 29
}

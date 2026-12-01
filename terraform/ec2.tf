# Latest Ubuntu 24.04 LTS AMI from Canonical (AMI ids differ per region, so look it up)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_key_pair" "deployer" {
  key_name   = "wanderlust-jenkins-key"
  public_key = file(pathexpand(var.public_key_path))
}

data "aws_vpc" "default" {
  default = true
}

resource "aws_security_group" "jenkins_master" {
  name        = "wanderlust-jenkins-master"
  description = "Jenkins master: SSH, Jenkins UI and SonarQube from my IP only"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Jenkins UI"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "SonarQube UI"
    from_port   = 9000
    to_port     = 9000
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  # Lets the Jenkins worker (same SG) reach Jenkins / SonarQube / SSH on the master and vice versa
  ingress {
    description = "All traffic between members of this SG"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "wanderlust-jenkins-master"
  }
}

resource "aws_instance" "jenkins_master" {
  lifecycle {
    ignore_changes = [ami]
  }

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.deployer.key_name
  vpc_security_group_ids = [aws_security_group.jenkins_master.id]
  iam_instance_profile   = aws_iam_instance_profile.jenkins_master.name

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = {
    Name = "wanderlust-jenkins-master"
  }
}

# Optional: the Jenkins worker described in the README. Same SG, so the master can SSH to it.
resource "aws_instance" "jenkins_worker" {
  lifecycle {
    ignore_changes = [ami]
  }

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.deployer.key_name
  vpc_security_group_ids = [aws_security_group.jenkins_master.id]
  iam_instance_profile   = aws_iam_instance_profile.jenkins_worker.name

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = {
    Name = "wanderlust-jenkins-worker"
  }
}

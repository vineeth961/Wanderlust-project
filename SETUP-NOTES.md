# Setup notes (personal fork)

GitHub: `vineeth961/Wanderlust-project` · AWS account `667747482143` · region `ap-southeast-2` (Sydney) · images in ECR

## 1. Placeholders you must fill in

| Where | Placeholder | What to put |
|---|---|---|
| `Jenkinsfile` (`environment`) | `INSTANCE_ID = "i-REPLACE_ME"` | EC2 instance id of one EKS worker node (`kubectl get nodes -o wide`, then find it in the EC2 console) |
| `GitOps/Jenkinsfile` | `YOUR_EMAIL@example.com` (4 places) | your email |
| Jenkins credential `jwt-secret` (Secret text) | the secret value | `openssl rand -hex 64`. The CI pipeline injects it into `backend/.env.docker` at build time, so it never lives in git |
| `backend/.env.docker`, `frontend/.env.docker` | `REPLACE_WITH_NODE_PUBLIC_IP` | node public IP. CI rewrites this automatically from `INSTANCE_ID`; set it by hand only for local/kubeadm runs |
| `terraform/terraform.tfvars` | `my_ip_cidr` | `echo "$(curl -s https://checkip.amazonaws.com)/32"` (also opens the NodePorts, so update it if your IP changes) |

The original `JWT_SECRET` was committed upstream, so treat it as public and never reuse it. Do not put a real secret in `.env.docker` and commit it; the pipeline injects it from the `jwt-secret` Jenkins credential.

## 2. What changed vs. the original

- `Jenkinsfile`, `GitOps/Jenkinsfile`: your repo URL, ECR registry instead of Docker Hub, region/instance-id env vars, git identity and "nothing to commit" handling in the CD job.
- `kubernetes/backend.yaml`, `frontend.yaml`: images now point at your ECR registry (the CD job rewrites the tag).
- `Automations/*.sh`: no hardcoded instance id; use `INSTANCE_ID` and `AWS_REGION`.
- `terraform/`: **everything in AWS is created and destroyed by Terraform**: two Jenkins EC2 machines, scoped IAM roles (no admin access, no access keys on servers), the EKS cluster and node group, both ECR repositories, and a security-group rule that opens the NodePort range to your IP only.
- `jenkins-shared-library/`: the `@Library('Shared')` functions the pipelines need (they were not in the original zip).
- README: region, EKS version (1.31 -> 1.35), kubectl/eksctl/argocd install URLs.
- `.gitignore` added.

## 3. Order of operations

```bash
# 0. Push this repo (from ~/Wanderlust-project, which already has origin set)
git add -A && git commit -m "Initial import, adapted for my AWS account" && git branch -M main && git push -u origin main

# 1. Shared library: push jenkins-shared-library/ to its OWN repo (vars/ at repo root)
#    e.g. github.com/vineeth961/Jenkins-Shared-Library, then register it in Jenkins as "Shared"

# 2. Stage 1: only the Jenkins machines (cheap), so you can set up Jenkins before paying for EKS
cd terraform
cp terraform.tfvars.example terraform.tfvars   # edit my_ip_cidr
terraform init
terraform apply -target=aws_instance.jenkins_master -target=aws_instance.jenkins_worker

# 3. Stage 2: the EKS cluster, nodes and ECR (about 15 minutes). A plain apply creates the rest.
terraform apply

# 4. On the Jenkins master (it has an IAM role, so no `aws configure` is needed):
aws eks update-kubeconfig --name wanderlust --region ap-southeast-2
kubectl get nodes
```

Then follow the README for Jenkins, SonarQube, Trivy, ArgoCD and monitoring (skip its `eksctl` steps).
- The OWASP tool installation must be named `dc`, the SonarQube scanner tool `Sonar`, and the SonarQube server `Sonar`.
- The Jenkins worker needs no admin role or `aws configure`: Terraform attaches a scoped role.
- NodePorts 30000-32767 are already open to your IP, so there are no security-group commands to run for the app, ArgoCD, Prometheus or Grafana.

## 4. Cost and cleanup

EKS 1.31 left standard support in Nov 2025 and reaches end of extended support on 26 Nov 2026, so use 1.35 or 1.36 (`kubernetes_version` in `terraform/variables.tf`). The cluster is also set to stay on standard support.

Compute left running costs money. When done, **one command removes everything** (cluster, nodes, ECR repos with their images, Jenkins machines, IAM roles, security groups):

```bash
# 1. remove anything Kubernetes created that Terraform does not know about (nothing here, but good habit)
kubectl delete namespace argocd wanderlust prometheus --ignore-not-found   # from the Jenkins master
# 2. then, from your laptop
cd terraform && terraform destroy
```

Afterwards check the console for leftovers (EC2 volumes, Elastic IPs, CloudFormation stacks) and your billing page the next day.

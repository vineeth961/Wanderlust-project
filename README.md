# Wanderlust: a DevSecOps pipeline on AWS EKS

A three-tier travel-blog application (React, Node.js/Express, MongoDB, Redis) delivered through a complete DevSecOps workflow: **Terraform** builds the AWS infrastructure, **Jenkins** builds, scans and publishes container images, **ArgoCD** deploys them to **Amazon EKS** from Git (GitOps), and **Prometheus, Grafana and Alertmanager** watch the cluster and send **email alerts**.

> The application is based on the open-source *Wanderlust Mega Project*. The infrastructure, pipelines, GitOps, monitoring and documentation in this repository are my own adaptation for my AWS account and GitHub repository.

<!-- SCREENSHOT 14: the running website. Put it right under the title. -->
![Wanderlust running on EKS](docs/screenshots/14-app-home.png)

---

## Table of contents

1. [What this project demonstrates](#1-what-this-project-demonstrates)
2. [Architecture](#2-architecture)
3. [Technology stack](#3-technology-stack)
4. [Repository structure](#4-repository-structure)
5. [The application](#5-the-application)
6. [Prerequisites](#6-prerequisites)
7. [Step 1: Infrastructure with Terraform](#7-step-1-infrastructure-with-terraform)
8. [Step 2: Configure Jenkins, the worker and SonarQube](#8-step-2-configure-jenkins-the-worker-and-sonarqube)
9. [Step 3: Connect to the cluster and deploy by hand](#9-step-3-connect-to-the-cluster-and-deploy-by-hand)
10. [Step 4: The CI pipeline](#10-step-4-the-ci-pipeline)
11. [Step 5: The CD pipeline and GitOps with ArgoCD](#11-step-5-the-cd-pipeline-and-gitops-with-argocd)
12. [Step 6: Monitoring and email alerts](#12-step-6-monitoring-and-email-alerts)
13. [Testing the whole workflow](#13-testing-the-whole-workflow)
14. [Security design](#14-security-design)
15. [Cost and teardown](#15-cost-and-teardown)
16. [Troubleshooting](#16-troubleshooting)
17. [Known limitations and next steps](#17-known-limitations-and-next-steps)
18. [Credits](#18-credits)

---

## 1. What this project demonstrates

| Area | What was built |
|---|---|
| **Infrastructure as Code** | Terraform creates the Jenkins servers, the EKS cluster and node group, ECR repositories, IAM roles and firewall rules. One `terraform destroy` removes everything. |
| **Continuous Integration** | A Jenkins pipeline checks out the code, scans it (Trivy, OWASP Dependency-Check, SonarQube), builds two Docker images and pushes them to Amazon ECR. |
| **Continuous Delivery / GitOps** | A second Jenkins job writes the new image tag into the Kubernetes manifests in Git. ArgoCD, running inside the cluster, notices the commit and updates the cluster. |
| **Kubernetes** | Deployments, Services (ClusterIP and NodePort), a namespace, persistent storage and DNS-based service discovery on EKS. |
| **Observability** | Prometheus metrics, Grafana dashboards and Alertmanager email alerts for the application's namespace and the cluster's nodes. |
| **Reliability checks** | <!-- CHECK: adjust this row to match your Jenkinsfile --> Unit tests, a post-deployment health check, and an automatic rollback when the check fails. |
| **Secrets handling** | The JWT signing secret and all tokens live in Jenkins credentials, not in Git. Servers use IAM roles instead of stored AWS keys. |

---

## 2. Architecture

```mermaid
flowchart LR
  Dev[Developer] -->|git push| GH[(GitHub)]

  subgraph AWS["AWS - ap-southeast-2"]
    subgraph JK["Jenkins servers (EC2)"]
      M["Master: Jenkins UI + SonarQube"]
      W["Worker: Docker, Trivy, AWS CLI"]
    end
    ECR[(Amazon ECR)]
    subgraph EKS["EKS cluster"]
      ARGO[ArgoCD]
      subgraph NS["namespace: wanderlust"]
        FE[frontend]
        BE[backend]
        MG[(MongoDB)]
        RD[(Redis)]
      end
      MON["Prometheus, Grafana, Alertmanager"]
    end
  end

  GH -->|poll or trigger| M
  M -->|runs jobs on| W
  W -->|push images| ECR
  W -->|commit new image tag| GH
  GH -->|ArgoCD polls Git| ARGO
  ARGO -->|apply manifests| NS
  ECR -->|nodes pull images| NS
  User[Browser] -->|NodePort 31000| FE
  User -->|NodePort 31100| BE
  FE --> BE
  BE --> MG
  BE --> RD
  MON -.->|scrapes metrics| NS
  MON -->|email alerts| Mail[Gmail SMTP]
```

### How a change reaches production

```mermaid
sequenceDiagram
  participant D as Developer
  participant G as GitHub
  participant CI as Jenkins CI (worker)
  participant R as Amazon ECR
  participant CD as Jenkins CD
  participant A as ArgoCD
  participant K as EKS cluster

  D->>G: push code
  D->>CI: start Wanderlust-CI (or automatic trigger)
  CI->>CI: Trivy, OWASP, SonarQube, quality gate
  CI->>CI: build backend and frontend images
  CI->>R: push images tagged with the build tag
  CI->>CD: start Wanderlust-CD with the same tags
  CD->>G: commit new image tags in kubernetes/*.yaml
  A->>G: poll for changes (about every 3 minutes)
  A->>K: apply the new manifests
  K->>R: pull the new images
  K->>K: rolling update of the pods
```

**The key idea:** the CD job never touches the cluster. It only changes files in Git. ArgoCD compares Git with the cluster and makes the cluster match. Git is the single source of truth, every deployment is a commit, and a rollback is `git revert`.

---

## 3. Technology stack

| Layer | Tool | Role |
|---|---|---|
| Application | React (Vite, TypeScript), Node.js, Express, MongoDB, Redis | The blog: UI, REST API, database and cache |
| Containers | Docker | Packages each part as an image |
| Registry | Amazon ECR | Stores the built images |
| IaC | Terraform | Creates all AWS resources |
| CI | Jenkins (master and worker) | Runs the pipelines |
| Pipeline library | Jenkins shared library | Reusable steps: checkout, scans, build, push |
| Security scans | Trivy, OWASP Dependency-Check | Known-vulnerable packages and misconfigurations |
| Code quality | SonarQube | Static analysis and a quality gate |
| Orchestration | Amazon EKS (Kubernetes 1.35) | Runs the application |
| GitOps | ArgoCD | Keeps the cluster in sync with Git |
| Monitoring | Prometheus, Grafana, Alertmanager (Helm chart `kube-prometheus-stack`) | Metrics, dashboards, email alerts |

---

## 4. Repository structure

```
.
├── backend/                  Express API, Dockerfile, unit and integration tests
├── frontend/                 React app (Vite) and Dockerfile
├── database/                 MongoDB Dockerfile (used by docker-compose)
├── kubernetes/               Manifests ArgoCD deploys (namespace wanderlust)
│   ├── backend.yaml          Deployment + NodePort Service (31100)
│   ├── frontend.yaml         Deployment + NodePort Service (31000)
│   ├── mongodb.yaml          Deployment + ClusterIP Service
│   ├── redis.yaml            Deployment + ClusterIP Service
│   ├── persistentVolume.yaml hostPath volume for MongoDB
│   └── persistentVolumeClaim.yaml
├── terraform/                All AWS infrastructure
│   ├── terraform.tf          Provider and version constraints
│   ├── variables.tf          Region, sizes, Kubernetes version, my_ip_cidr
│   ├── ec2.tf                Jenkins master and worker, key pair, security group
│   ├── iam.tf                IAM roles for the Jenkins machines
│   ├── eks.tf                EKS cluster, node group, NodePort firewall rule, access entries
│   ├── ecr.tf                The two ECR repositories
│   └── outputs.tf            IPs, ECR registry, kubeconfig command
├── jenkins-shared-library/   Reusable pipeline steps (vars/*.groovy)
├── Jenkinsfile               CI pipeline
├── GitOps/Jenkinsfile        CD pipeline (updates image tags in Git)
├── Automations/              Scripts that write the node IP into the frontend config
├── docker-compose.yml        Local run of all four containers
└── docs/screenshots/         Images used by this README
```

---

## 5. The application

Four containers work together:

```
Browser ──► frontend (React, port 5173)
   │
   └─────► backend (Express, port 8080) ──► MongoDB (27017)   posts and users
                                      └───► Redis   (6379)    cache of post lists
```

- **Frontend:** the browser downloads the app from the frontend and then calls the **backend directly** at `http://<node-ip>:31100`. That address is written into the frontend image when it is built, which is why the CI pipeline looks up the node's public IP first.
- **Backend:** a REST API at `/api/posts` and `/api/auth`. It connects to MongoDB and Redis by Kubernetes service name (`mongo-service`, `redis-service`).
- **MongoDB:** stores posts and users. The database starts empty and is created on first use.
- **Redis:** caches post lists. It is optional at start-up: if Redis isn't reachable when the backend starts, the backend runs without a cache.

### Run it locally first

```bash
git clone https://github.com/vineeth961/Wanderlust-project.git
cd Wanderlust-project

# local values (do not commit these edits)
sed -i 's|^VITE_API_PATH=.*|VITE_API_PATH="http://localhost:31100"|' frontend/.env.docker
sed -i 's|^FRONTEND_URL=.*|FRONTEND_URL="http://localhost:5173"|' backend/.env.docker
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=\"$(openssl rand -hex 64)\"|" backend/.env.docker

docker compose up --build
```

Open `http://localhost:5173`. Check `http://localhost:31100/api/posts` returns `[]`. Stop with `docker compose down` and restore the files with `git checkout -- frontend/.env.docker backend/.env.docker`.

---

## 6. Prerequisites

- An AWS account and an IAM user with permissions for EC2, IAM, EKS and ECR (a personal learning account with `AdministratorAccess` and MFA is simplest).
- On your laptop: `git`, Docker with the compose plugin, AWS CLI v2, Terraform 1.5 or newer.
- An SSH key pair at `~/.ssh/id_ed25519(.pub)`.
- A GitHub account and a **fine-grained personal access token** with **Contents: Read and write** on this repository only.
- A Gmail account with 2-Step Verification, for an **app password** (email alerts).
- A budget alarm in AWS Billing before you create anything.

> **Region:** everything runs in `ap-southeast-2` (Sydney). Set `export AWS_DEFAULT_REGION=ap-southeast-2`.

---

## 7. Step 1: Infrastructure with Terraform

All AWS resources are in `terraform/`. Terraform reads every `.tf` file in the folder together.

| File | What it creates |
|---|---|
| `ec2.tf` | Two Ubuntu 24.04 servers (Jenkins master and worker), an SSH key pair, and a security group that opens SSH (22), Jenkins (8080) and SonarQube (9000) **only to your IP**. |
| `iam.tf` | One IAM role per Jenkins server. The worker may push to ECR and describe EC2; the master may use `kubectl` and push to ECR. No access keys are stored on any server. |
| `ecr.tf` | Repositories `wanderlust-backend-beta` and `wanderlust-frontend-beta` (`force_delete` so destroy works with images inside). |
| `eks.tf` | The EKS control plane, a managed node group (2 nodes), a firewall rule opening NodePorts 30000 to 32767 **to your IP only**, and access entries that make the Jenkins master a cluster admin. |

### Configure and create

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# set your current public IP
sed -i "s|^my_ip_cidr.*|my_ip_cidr = \"$(curl -s https://checkip.amazonaws.com)/32\"|" terraform.tfvars
```

If your account is on the AWS Free plan, large default instance types are refused. Add these to `terraform.tfvars` (check what your region offers first):

```
instance_type      = "m7i-flex.large"
node_instance_type = "m7i-flex.large"
```

**Stage 1: only the Jenkins servers** (cheap, so you can set up Jenkins before paying for EKS):

```bash
terraform init
terraform apply -target=aws_instance.jenkins_master -target=aws_instance.jenkins_worker
```

**Stage 2: the cluster, nodes and ECR** (about 15 to 30 minutes):

```bash
terraform plan      # read it: the line must say "0 to destroy"
terraform apply
```

<!-- SCREENSHOT 01: terminal showing "Apply complete!" and the outputs. -->
![Terraform apply complete](docs/screenshots/01-terraform-apply.png)

<!-- SCREENSHOT 02: AWS console, EC2 instances list (master, worker, two EKS nodes). -->
![EC2 instances](docs/screenshots/02-aws-ec2-instances.png)

<!-- SCREENSHOT 03: AWS console, EKS cluster "wanderlust" Active, with the node group. -->
![EKS cluster](docs/screenshots/03-eks-cluster.png)

**Rules that avoid expensive mistakes**

1. **Always read the `Plan:` line before typing `yes`.** Any `destroy` or `must be replaced` on a server you care about means stop. (An early plan wanted to replace both Jenkins servers because a newer Ubuntu image had been published. The `lifecycle { ignore_changes = [ami] }` block in `ec2.tf` prevents that.)
2. **Your home IP changes.** When SSH, Jenkins or the NodePorts stop answering, update `my_ip_cidr` in `terraform.tfvars` and run `terraform apply`.
3. **Public IPs of EC2 servers change when you stop and start them.** Use the private IPs between machines. Run `terraform apply -refresh-only` to refresh what `terraform output` shows.

---

## 8. Step 2: Configure Jenkins, the worker and SonarQube

### What the two Jenkins servers do

- **Master (controller):** hosts the Jenkins web page, stores jobs and credentials, and schedules builds. SonarQube also runs here.
- **Worker (agent, label `Node`):** runs the builds. It has Docker, Trivy and the AWS CLI. Keeping builds on a separate machine protects the master from heavy load, and build code never runs next to the stored secrets.

### Prepare the master (SSH in as `ubuntu`)

```bash
sudo apt-get update -y
sudo apt-get install -y docker.io unzip
sudo usermod -aG docker ubuntu
sudo sysctl -w vm.max_map_count=524288
sudo sysctl -w fs.file-max=131072
echo 'vm.max_map_count=524288' | sudo tee /etc/sysctl.d/99-sonarqube.conf
# log out and back in so the docker group applies
```

Install Jenkins (Java 21 plus the Jenkins apt repository), then start SonarQube. The `-e SONAR_VALIDATEWEBHOOKS=false` setting is needed because SonarQube otherwise refuses a webhook that points to a private IP:

```bash
docker run -d --name sonarqube --restart unless-stopped -p 9000:9000 \
  -e SONAR_VALIDATEWEBHOOKS=false \
  -v sonarqube_data:/opt/sonarqube/data \
  -v sonarqube_extensions:/opt/sonarqube/extensions \
  -v sonarqube_logs:/opt/sonarqube/logs \
  sonarqube:community
```

> Tip: when pasting many commands into a terminal, put them in a script and run the script. Package installs can prompt for input and swallow the rest of a pasted block.

### Prepare the worker

Install Java 21, Docker, `git`, `unzip`, the AWS CLI v2 and Trivy, add `ubuntu` to the `docker` group, and create `~/jenkins`. Verify it can reach AWS with its own role (no keys):

```bash
aws sts get-caller-identity     # the ARN should contain assumed-role/wanderlust-jenkins-worker
```

### Connect the worker to Jenkins

1. On the master create a key pair for the agent connection, then add its **public** line to `~/.ssh/authorized_keys` of the `ubuntu` user on the worker.
2. In Jenkins add a credential: kind **SSH Username with private key**, ID `worker-ssh`, username `ubuntu`, and the private key.
3. **Manage Jenkins → Nodes → New node**: name `worker`, Permanent Agent, 2 executors, remote root `/home/ubuntu/jenkins`, label **`Node`**, launch via SSH to the worker's **private IP**, credential `worker-ssh`, host key strategy *Non verifying* (acceptable inside a private network for a lab).

<!-- SCREENSHOT 05: Manage Jenkins > Nodes showing "worker" online. -->
![Jenkins worker online](docs/screenshots/05-jenkins-nodes.png)

### Plugins and tools

Plugins: **OWASP Dependency-Check**, **SonarQube Scanner**, **Pipeline: Stage View**, **Email Extension** (optional).

Under **Manage Jenkins → Tools**, create (names must match exactly, because the pipelines use them):

| Tool | Name | Notes |
|---|---|---|
| SonarQube Scanner | `Sonar` | Install automatically |
| Dependency-Check | `dc` | Install automatically from github.com, choose the newest version |
| Git | `Default` | Normally already present |

### SonarQube

1. Open `http://<master-public-ip>:9000`, log in as `admin` and set a new password.
2. Create a token (**My Account → Security**). A *User token* is the safest choice if a *Global analysis token* is refused with HTTP 401.
3. **Administration → Configuration → Webhooks → Create**: name `jenkins`, URL `http://<master-private-ip>:8080/sonarqube-webhook/` (private IP, trailing slash). Without this webhook the quality-gate stage waits until it times out.

<!-- SCREENSHOT 08: SonarQube project "wanderlust" with the Quality Gate result. -->
![SonarQube dashboard](docs/screenshots/08-sonarqube-dashboard.png)

### Jenkins credentials

| ID | Kind | Holds | Used by |
|---|---|---|---|
| `worker-ssh` | SSH private key | The agent key | Master logging in to the worker |
| `Github-cred` | Username + password | GitHub username and fine-grained token (Contents: read/write) | CD job pushing the tag commit |
| `Sonar-token` | Secret text | SonarQube token | The SonarQube server entry |
| `jwt-secret` | Secret text | Output of `openssl rand -hex 64` | Injected into the backend image build |
| `nvd-api-key` *(optional)* | Secret text | Free NVD API key | OWASP Dependency-Check |

<!-- SCREENSHOT 06: Credentials list. IDs are fine to show; secrets are masked by Jenkins. -->
![Jenkins credentials](docs/screenshots/06-jenkins-credentials.png)

### Jenkins system settings

**Manage Jenkins → System**:

- **SonarQube servers → Add**: name `Sonar`, URL `http://<master-private-ip>:9000`, token credential `Sonar-token`.
- **Global Trusted Pipeline Libraries → Add**: name `Shared`, default version `main`, Modern SCM → Git, repository `https://github.com/vineeth961/Wanderlust-project.git`, **Library Path** `jenkins-shared-library`.

<!-- SCREENSHOT 07: the SonarQube server entry and the Shared library entry in System settings. -->
![Jenkins system configuration](docs/screenshots/07-jenkins-global-config.png)

### The shared library

Every file in `jenkins-shared-library/vars/` is one reusable pipeline step. The file name is the command:

| Command | What it does |
|---|---|
| `code_checkout(url, branch)` | Clones the repository |
| `trivy_scan()` | `trivy fs .` scan of the files |
| `owasp_dependency()` | Dependency-Check with the `dc` tool, non-blocking (`catchError`) |
| `sonarqube_analysis(server, name, key)` | Runs `sonar-scanner` through `withSonarQubeEnv` |
| `sonarqube_code_quality()` | Waits for the quality-gate result (needs the webhook) |
| `docker_build(image, tag, registry)` | `docker build -t registry/image:tag .` |
| `docker_push(image, tag, registry)` | Logs in to ECR using the worker's IAM role and pushes |

Test the setup with two throw-away jobs: a Freestyle job restricted to label `Node` that runs `hostname; docker version; trivy --version; aws sts get-caller-identity`, and a Pipeline job that calls `@Library('Shared') _` and `code_checkout(...)`.

---

## 9. Step 3: Connect to the cluster and deploy by hand

Deploying manually first shows what the pipelines will automate later.

On the Jenkins master (it authenticates with its IAM role, no keys):

```bash
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl && sudo mv kubectl /usr/local/bin/
aws eks update-kubeconfig --name wanderlust --region ap-southeast-2
kubectl get nodes -o wide
```

<!-- SCREENSHOT 13a: kubectl get nodes -o wide and kubectl get pods -A. -->
![Cluster nodes and system pods](docs/screenshots/13-kubectl-pods.png)

### Kubernetes concepts used

| Concept | Where it appears |
|---|---|
| **Deployment** | Keeps the requested number of pods running and performs rolling updates when the `image:` line changes. |
| **Service (ClusterIP)** | `mongo-service` and `redis-service`: stable internal DNS names, reachable only inside the cluster. |
| **Service (NodePort)** | `frontend-service` on 31000 and `backend-service` on 31100: a port opened on every node. |
| **Namespace** | `wanderlust` groups the application. |
| **PersistentVolume / Claim** | MongoDB's `hostPath` volume at `/data/db` on a node's disk. |
| **DNS** | The backend connects to `mongodb://mongo-service/wanderlust`; cluster DNS resolves the name. |

### Build and push the first images, then apply

```bash
# on the master: clone the repo, then write the node IP and a JWT secret into the config
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}')
sed -i "s|^VITE_API_PATH=.*|VITE_API_PATH=\"http://${NODE_IP}:31100\"|" frontend/.env.docker
sed -i "s|^FRONTEND_URL=.*|FRONTEND_URL=\"http://${NODE_IP}:31000\"|" backend/.env.docker
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=\"$(openssl rand -hex 64)\"|" backend/.env.docker

REGISTRY=<ACCOUNT_ID>.dkr.ecr.ap-southeast-2.amazonaws.com
aws ecr get-login-password --region ap-southeast-2 | docker login --username AWS --password-stdin $REGISTRY
docker build -t $REGISTRY/wanderlust-backend-beta:v1 backend
docker build -t $REGISTRY/wanderlust-frontend-beta:v1 frontend
docker push $REGISTRY/wanderlust-backend-beta:v1
docker push $REGISTRY/wanderlust-frontend-beta:v1

kubectl create namespace wanderlust
kubectl apply -f kubernetes/
kubectl get pods -n wanderlust -w
```

Open `http://<node-public-ip>:31000`. The home page shows grey placeholders until the first post exists; use **Create post** to add one. Do not commit the edited `.env.docker` files.

Before handing over to ArgoCD, remove the manual deployment: `kubectl delete namespace wanderlust`.

<!-- SCREENSHOT 14b: a post created through "Create post", visible on the home page. -->

---

## 10. Step 4: The CI pipeline

Create a Jenkins **Pipeline** job named **`Wanderlust-CI`**: *Pipeline script from SCM*, Git, this repository, branch `*/main`, script path `Jenkinsfile`. Set `INSTANCE_ID` in the Jenkinsfile's `environment` block to the instance ID of one EKS node (the pipeline asks AWS for that node's public IP and writes it into the frontend image):

```bash
kubectl get nodes -o jsonpath='{.items[0].spec.providerID}' | awk -F/ '{print $NF}'
```

Jenkins learns a pipeline's parameters only after the job has run once. Run **Build Now** once (it may stop at *Validate Parameters*), then use **Build with Parameters**.

### Stages in order

| # | Stage | What happens | Protects against |
|---|---|---|---|
| 1 | Validate Parameters | Chooses the image tags (typed, or `build-<number>`) | Unversioned releases |
| 2 | Workspace cleanup | Wipes the worker's workspace | Leftovers from old builds |
| 3 | Git: Code Checkout | Clones `main` through the shared library | n/a |
| 4 | Trivy: Filesystem scan | Scans files for vulnerable packages, bad config, leaked secrets | Known CVEs, committed secrets |
| 5 | OWASP: Dependency check | Compares dependencies with the NVD database (needs a free NVD API key to work; non-blocking) | Vulnerable libraries |
| 6 | SonarQube: Code Analysis | Sends the code to SonarQube | Bugs, code smells, security hotspots |
| 7 | SonarQube: Quality Gate | Waits for SonarQube's verdict through the webhook | Poor-quality code |
| 8 | Exporting environment variables | In parallel: writes the node IP into `frontend/.env.docker`; injects the `jwt-secret` into `backend/.env.docker` | Images that don't know the API address; secrets in Git |
| 9 | Docker: Build Images | Builds backend and frontend images | Broken code |
| 10 | Docker: Push to ECR | Logs in with the worker's IAM role and pushes both images | n/a |
| 11 | Post actions | Archives reports and starts `Wanderlust-CD` with the same tags | n/a |

<!-- SCREENSHOT 09: Wanderlust-CI Stage View, all stages green (OWASP may be yellow). -->
![CI stage view](docs/screenshots/09-ci-stage-view.png)

<!-- SCREENSHOT 04: ECR repositories with the pushed image tags. -->
![ECR images](docs/screenshots/04-ecr-repositories.png)

<!-- SCREENSHOT 20 (optional): the Trivy report excerpt or the Console log of the Trivy stage. -->

### Optional: make CI start by itself

The original design uses a button. GitHub cannot call a Jenkins server that only allows your own IP, so use **polling**: Jenkins asks GitHub for new commits every couple of minutes.

1. In the CI job, add the Git behaviour **Polling ignores commits in certain paths** with excluded region `kubernetes/.*`, so the CD job's own commits do not start another build (otherwise CI and CD would loop forever).
2. Add `triggers { pollSCM('H/2 * * * *') }` to the Jenkinsfile and let the tag default to `build-${BUILD_NUMBER}` when no tag is typed.

### Honest note about the tests

The backend's `npm run test` step runs inside `docker build`. Its integration tests need a MongoDB that does not exist at build time, so several fail, and `tests/teardown.js` calls `process.exit(0)`, which forces a success exit code. <!-- CHECK: if you fixed the test gate (for example by running only unit tests and removing the forced exit), replace this paragraph with what you did. -->

---

## 11. Step 5: The CD pipeline and GitOps with ArgoCD

### The CD job

Create **`Wanderlust-CD`**: same settings, script path `GitOps/Jenkinsfile`. Create it **before** CI, because CI starts it by name.

What it does:

1. Validates that both image tags were given.
2. Checks out the repository.
3. Rewrites the `image:` lines in `kubernetes/backend.yaml` and `kubernetes/frontend.yaml` with `sed`.
4. Commits as `jenkins` and pushes to `main` with the `Github-cred` credential.
5. <!-- CHECK: adjust to your Jenkinsfile --> Runs a post-deployment **health check** (`HEALTH CHECK PASSED` or `FAILED`). If it fails, the job **reverts the tag commit**, which makes ArgoCD roll the cluster back to the previous images.

<!-- SCREENSHOT 10: Wanderlust-CD Stage View including the health check stage. -->
![CD stage view](docs/screenshots/10-cd-stage-view.png)

<!-- SCREENSHOT 11: GitHub commit made by Jenkins that changes the image tags. -->
![Commit from Jenkins](docs/screenshots/11-github-cd-commit.png)

### Install ArgoCD

```bash
kubectl create namespace argocd
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl patch svc argocd-server -n argocd -p '{"spec": {"type": "NodePort"}}'
kubectl get svc argocd-server -n argocd           # use the port mapped to 443
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

Open `https://<node-public-ip>:<https-nodeport>` (accept the self-signed certificate warning) and log in as `admin`. Because ArgoCD runs *inside* the cluster it manages, the built-in destination `https://kubernetes.default.svc` works and no extra cluster registration is needed.

### Create the application

```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: wanderlust
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/vineeth961/Wanderlust-project.git
    targetRevision: main
    path: kubernetes
  destination:
    server: https://kubernetes.default.svc
    namespace: wanderlust
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
EOF
```

- **automated** sync applies Git changes without a click.
- **prune** deletes cluster resources that were removed from Git.
- **selfHeal** reverts manual changes made directly in the cluster.

Check it:

```bash
kubectl get applications -n argocd        # Synced and Healthy
kubectl get deploy -n wanderlust -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

<!-- SCREENSHOT 12: ArgoCD application tree, Synced and Healthy. -->
![ArgoCD application](docs/screenshots/12-argocd-app.png)

<!-- SCREENSHOT 13b: kubectl output showing the :vN image tags and running pods. -->

---

## 12. Step 6: Monitoring and email alerts

Install the `kube-prometheus-stack` Helm chart on the Jenkins master. It bundles **Prometheus** (collects metrics), **Grafana** (dashboards), **Alertmanager** (sends alerts), **kube-state-metrics** (object state such as replicas) and **node-exporter** (machine metrics).

### 1. Create the values file

Create `~/monitoring-values.yaml` on the master. **Never commit the real file**: it holds a Gmail app password. Replace the three `YOUR_EMAIL` entries and `YOUR_APP_PASSWORD`:

```yaml
grafana:
  service: {type: NodePort, nodePort: 32000}
prometheus:
  service: {type: NodePort, nodePort: 32090}
  prometheusSpec: {retention: 2d}
alertmanager:
  service: {type: NodePort, nodePort: 32093}
  config:
    global:
      smtp_smarthost: 'smtp.gmail.com:587'
      smtp_from: 'YOUR_EMAIL'
      smtp_auth_username: 'YOUR_EMAIL'
      smtp_auth_password: 'YOUR_APP_PASSWORD'
    route:
      group_by: ['namespace', 'alertname']
      group_wait: 30s
      group_interval: 5m
      repeat_interval: 4h
      receiver: 'null'
      routes:
        - receiver: 'email'
          matchers: ['namespace = "wanderlust"', 'severity =~ "warning|critical"']
        - receiver: 'email'
          matchers: ['alertname =~ "KubeNodeNotReady|KubeNodeUnreachable"']
    receivers:
      - name: 'null'
      - name: 'email'
        email_configs:
          - to: 'YOUR_EMAIL'
            send_resolved: true
kubeControllerManager: {enabled: false}
kubeScheduler: {enabled: false}
kubeEtcd: {enabled: false}
kubeProxy: {enabled: false}
additionalPrometheusRulesMap:
  wanderlust:
    groups:
      - name: wanderlust
        rules:
          - alert: WanderlustAppDown
            expr: kube_deployment_status_replicas_available{namespace="wanderlust"} < 1
            for: 1m
            labels: {severity: critical}
            annotations: {summary: "{{ $labels.deployment }} has no available pod"}
          - alert: WanderlustPodNotReady
            expr: kube_deployment_status_replicas_unavailable{namespace="wanderlust"} > 0
            for: 2m
            labels: {severity: warning}
            annotations: {summary: "{{ $labels.deployment }} has a pod that is not ready"}
          - alert: WanderlustPodRestarting
            expr: increase(kube_pod_container_status_restarts_total{namespace="wanderlust"}[10m]) > 2
            labels: {severity: warning}
            annotations: {summary: "{{ $labels.pod }} keeps restarting"}
```

```bash
chmod 600 ~/monitoring-values.yaml
```

The control-plane components (`kubeControllerManager`, `kubeScheduler`, `kubeEtcd`, `kubeProxy`) are disabled because EKS does not expose them.

### 2. Install

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version 94.4.1 -n prometheus --create-namespace -f ~/monitoring-values.yaml
kubectl -n prometheus get pods
```

### 3. Open the tools

| Tool | Address |
|---|---|
| Grafana (user `admin`) | `http://<node-ip>:32000` |
| Prometheus | `http://<node-ip>:32090` |
| Alertmanager | `http://<node-ip>:32093` |

```bash
kubectl -n prometheus get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

In Grafana open **Dashboards → Kubernetes / Compute Resources / Namespace (Pods)** and select `wanderlust`. The four "Utilisation" tiles stay at "No data" because the manifests do not set CPU and memory *requests and limits*.

<!-- SCREENSHOT 15: the Grafana Namespace (Pods) dashboard for wanderlust. -->
![Grafana dashboard](docs/screenshots/15-grafana-dashboard.png)

### The alert rules

| Alert | Condition | Severity | Meaning |
|---|---|---|---|
| `WanderlustAppDown` | No available replica of a deployment for 1 minute | critical | A part of the app is down |
| `WanderlustPodNotReady` | A deployment has an unavailable pod for 2 minutes | warning | A rollout is stuck or a pod is unhealthy |
| `WanderlustPodRestarting` | More than 2 container restarts in 10 minutes | warning | Crash loop |
| `KubeNodeNotReady` / `KubeNodeUnreachable` | Built-in chart rules | | A cluster node is unhealthy |

`Watchdog` is a built-in alert that always fires to prove Prometheus can reach Alertmanager, and it is routed to the `null` receiver.

<!-- SCREENSHOT 17: Alertmanager page showing the Watchdog alert and, during the test, the Wanderlust alert. -->
![Alertmanager](docs/screenshots/17-alertmanager.png)

### Test the email path

Send a fake alert that matches the route (wait about a minute, then check inbox and spam):

```bash
curl -XPOST http://<node-ip>:32093/api/v2/alerts -H 'Content-Type: application/json' \
  -d '[{"labels":{"alertname":"EmailTest","namespace":"wanderlust","severity":"warning"},"annotations":{"summary":"test email"}}]'
```

If no email arrives, read why:

```bash
kubectl -n prometheus logs -l app.kubernetes.io/name=alertmanager -c alertmanager --tail=30
```

`535 Username and Password not accepted` means a wrong app password. A timeout means the cluster cannot reach Gmail.

### Test a real alert

Run `Wanderlust-CD` with a deliberately bad image tag (for example `bad-test` for both). Kubernetes cannot pull that image, so a new pod never becomes ready and `WanderlustPodNotReady` should fire after its `for` period. If the automatic rollback finishes before that period, the alert never fires: lower `for: 2m` to `30s` for the test and run `helm upgrade` again.

<!-- SCREENSHOT 16: Prometheus > Alerts page with WanderlustPodNotReady Pending or Firing. -->
![Prometheus alerts](docs/screenshots/16-prometheus-alerts.png)

<!-- SCREENSHOT 18: the alert email and the "resolved" email (blur personal details). -->
![Alert email](docs/screenshots/18-alert-email.png)

> These alerts watch Kubernetes object and node state. They do not measure website response times or application error rates.

---

## 13. Testing the whole workflow

1. **Change something visible** and push (for example the heading in `frontend/src/components/hero.tsx`).
2. **Run `Wanderlust-CI`** (or wait for the poll). All stages should finish; OWASP may be yellow.
3. **Check Git:** CD added a commit that changes the image lines in `kubernetes/*.yaml` to the new tag.
4. **Watch ArgoCD** update the application. Speed it up with
   `kubectl annotate application wanderlust -n argocd argocd.argoproj.io/refresh=hard --overwrite`.
5. **Watch the rollout:** `kubectl get pods -n wanderlust -w` shows new pods starting and old ones going away.
6. **Reload the site** (Ctrl+F5) and see the change.
7. **Roll back** with `git revert` of the tag commit, push, and watch ArgoCD restore the previous images.
8. **Failure demo:** run CD with a bad tag and watch the health check, the alert email, the rollback and the resolved email.

<!-- SCREENSHOT 19: Jenkins console of the bad-tag run showing the failed health check and the rollback. -->
![Rollback demo](docs/screenshots/19-rollback-demo.png)

---

## 14. Security design

| Topic | What is done |
|---|---|
| **No stored AWS keys** | The Jenkins servers use IAM roles through instance profiles. |
| **Least privilege** | The worker's role allows only ECR push and EC2 describe. The master's role allows EKS describe, ECR push and EC2 describe. |
| **Network** | SSH, Jenkins, SonarQube and the NodePort range are open only to one IP (`my_ip_cidr`). Master and worker talk over private IPs. |
| **Secrets** | The JWT secret, GitHub token and SonarQube token are Jenkins credentials. The repository holds only placeholders. The Gmail app password stays in a local file that is never committed. |
| **Supply chain** | Trivy and OWASP Dependency-Check scan dependencies; SonarQube analyses the code. |
| **Cluster access** | EKS *access entries* grant the master cluster-admin through its IAM role. |
| **Docker** | The `ubuntu` user is in the `docker` group. (`chmod 777 /var/run/docker.sock`, which some guides suggest, is deliberately not used.) |

---

## 15. Cost and teardown

Running everything costs real money: the EKS control plane is billed per hour, plus the two EKS nodes and the two Jenkins servers. Roughly **USD 10 to 15 per day** while all of it runs (check the AWS pricing pages for your region).

**Pause between sessions:** stop the two Jenkins EC2 instances, scale nodes with `terraform apply -var node_count=0`, or destroy everything. The EKS control plane keeps billing even with zero nodes.

**Remove everything:**

```bash
# on the Jenkins master: remove what Kubernetes created
helm uninstall monitoring -n prometheus
kubectl delete namespace argocd wanderlust prometheus --ignore-not-found

# on your laptop
cd terraform
terraform destroy      # check the plan lists only wanderlust resources, then type yes
```

It should end with `Destroy complete!`. Afterwards check the AWS console for leftovers (EC2 volumes, Elastic IPs, EKS, ECR) and your Billing page the next day.

---

## 16. Troubleshooting

Real problems met while building this project:

| Symptom | Cause | Fix |
|---|---|---|
| SSH, Jenkins or NodePorts time out | Your home IP changed | Update `my_ip_cidr`, check the plan shows `0 to destroy`, run `terraform apply` |
| `terraform plan` wants to **replace** the Jenkins servers | A newer Ubuntu image was published | `lifecycle { ignore_changes = [ami] }` in `ec2.tf` |
| `The specified instance type is not eligible for Free Tier` | Free-plan account | Use `m7i-flex.large` in `terraform.tfvars` |
| `terraform apply` hangs on the EKS cluster although AWS says `ACTIVE` | Terraform's wait stalled | Ctrl+C once, then `terraform untaint aws_eks_cluster.this` (or `terraform import aws_eks_cluster.this wanderlust`), then plan again |
| SonarQube webhook: *Invalid URL ... not allowed for webhooks* | Private IP is blocked by default | Recreate the container with `-e SONAR_VALIDATEWEBHOOKS=false` |
| SonarQube stage: `401 Unauthorized` | Wrong or unusable token | Create a **User token** and update `Sonar-token` |
| OWASP: `Invalid API Key, length of 0` | The new NVD feed needs an API key | Request a free NVD key, add credential `nvd-api-key`; the stage is non-blocking meanwhile |
| OWASP: `Couldn't find any executable in "null"` | Tool name mismatch | The Dependency-Check tool must be named exactly `dc` |
| `docker: permission denied` on the worker | Agent started before the group change | Add `ubuntu` to `docker`, then disconnect and relaunch the agent |
| Library `Shared` not found / no DSL method `code_checkout` | Library name or Library Path wrong | Name `Shared`, Library Path `jenkins-shared-library` |
| Email step fails the job | SMTP not configured in Jenkins | Alerting is done by Alertmanager instead; the Jenkins email block is removed |
| `mongo` and `redis` pods `Pending`; PV `Released` | Old claim reference left after the namespace was deleted | `kubectl patch pv mongo-pv -p '{"spec":{"claimRef":null}}'` |
| Backend log: `Error connecting to Redis` | Backend started before Redis was ready and never retries | `kubectl rollout restart deploy/backend-deployment -n wanderlust` |
| Home page shows grey placeholder boxes | The post list is empty (the app shows skeletons when empty) | Add a post with **Create post** |
| ArgoCD page unreachable | Wrong scheme or IP | Use `https://`, accept the certificate, try the other node's IP |
| `git push` rejected | Jenkins pushed to `main` | `git pull` first |
| No alert email | Gmail credentials or routing | Send the fake alert (section 12) and read the Alertmanager log |

---

## 17. Known limitations and next steps

This is a learning project, so it takes deliberate shortcuts:

- **Frontend runs the Vite development server** inside the container. Production would serve a built bundle with nginx.
- **No domain, HTTPS or load balancer.** Traffic uses node public IPs and NodePorts over HTTP. Production: Ingress or an ALB with TLS.
- **`hostPath` storage:** MongoDB's data lives on one node's disk and is lost if that node is replaced. Production: EBS volumes (EBS CSI driver) or a managed database.
- **The node IP is baked into the frontend image,** so a replaced node makes it stale until the next CI run.
- **No readiness or liveness probes and no resource requests/limits.** Rolling updates cannot tell whether the app is truly ready, and Grafana's utilisation tiles have no data.
- **Single replica of everything.**
- **The backend does not retry Redis** if it is unavailable at start-up, and it exits when Redis disappears later.
- **Config baked into images** (`.env.docker`). Production: Kubernetes Secrets or AWS Secrets Manager.
- **Test gate and SonarQube gate are not enforcing** (see the note in section 10).

Good next steps, in order: add probes and resource limits, fix the test gate, move storage to EBS, add an Ingress with TLS and a domain, serve the frontend through nginx, move secrets to Secrets Manager, and add application-level alerts (HTTP error rate and latency).

---

## 18. Credits

- Application: the open-source *Wanderlust Mega Project*. See `LICENSE`.
- Infrastructure, pipelines, GitOps, monitoring, alerting and this documentation: built and adapted by **vineeth961**.

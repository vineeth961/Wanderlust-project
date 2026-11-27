# Wanderlust Deployment on Kubernetes

### In this project, we will learn about how to deploy wanderlust application on Kubernetes.

### Pre-requisites to implement this project:
-  Create 2 AWS EC2 instance (Ubuntu) with instance type t2.medium and root volume 29GB.
-  Setup <a href="kubeadm.md"><u> Kubeadm </a></u>

#
## Steps for Kubernetes deployment:

1) Become root user :
```bash
sudo su
```

#
2) Clone code from remote repository (GitHub) :
```bash
git clone https://github.com/vineeth961/Wanderlust-project.git
```

#
3) Verify nodes are in ready state or not :
```bash
kubectl get nodes
```
![Alt text](assets/nodes.png)

#
4) Create kubernetes namespace :
```bash
kubectl create namespace wanderlust
```
![Namespace](assets/namespace%20create.png)

#
5) Update kubernetes config context : 
```bash
kubectl config set-context --current --namespace wanderlust
```
![Update context](assets/context%20wanderlust.png)

#
6) Enable DNS resolution on kubernetes cluster :

- Check coredns pod in kube-system namespace and you will find <i> Both coredns pods are running on master node </i>

```bash
kubectl get pods -n kube-system -o wide | grep -i core
```
![Alt text](assets/get-coredns.png)

- Above step will run coredns pod on worker node as well for DNS resolution

```bash
kubectl edit deploy coredns -n kube-system -o yaml
```
<i> Make replica count from 2 to 4 </i>

![replica 4](assets/edit-coredns.png)

#
7) Navigate to frontend directory :
```bash
cd frontend
```

#
8) Edit .env.docker file and change the public IP Address with your worker node public IP :
```bash
vi .env.docker
```
![IP](assets/frontend.env.docker.png)

#
9) Build frontend docker image : 
```bash
docker build -t 667747482143.dkr.ecr.ap-southeast-2.amazonaws.com/wanderlust-frontend-beta:v2.1.8 .
```
![Dockerfile frontend](assets/docker%20frontend%20build.png)

#
10) Navigate to backend directory :
```bash
cd ../backend/
```

#
11) Open .env.docker file and edit below variables : 

    - MONGODB_URI: \<your-mongodb-servicename>
    - REDIS_URL: \<your-redis-servicename>
    - FRONTEND_URL: \<your-workernode-publicIP>

> Note: To get service names, check <u>mongodb.yaml, redis.yaml</u>

![Backend env file](assets/backend.env.docker.png)

#
12) Build backend docker image : 
```bash
docker build -t 667747482143.dkr.ecr.ap-southeast-2.amazonaws.com/wanderlust-backend-beta:v2.1.8 .
```
![Backend dockerfile](assets/docker%20backend%20build.png)

#
13) Check docker images:
```bash
docker images
```
![docker images](assets/docker%20images.png)

#
14) Login to DockerHub and push image to DockerHub
```bash
docker login
```
![docker login](assets/docker%20login.png)

```bash
docker push 667747482143.dkr.ecr.ap-southeast-2.amazonaws.com/wanderlust-frontend-beta:v2.1.8
docker push 667747482143.dkr.ecr.ap-southeast-2.amazonaws.com/wanderlust-backend-beta:v2.1.8
```

#
15) Once, Image is pushed to DockerHub, navigate to kubernetes directory
```bash
cd ../kubernetes
```

#
16) Apply manifests file the below order:

    - Create persistent volume :
    ```bash
    kubectl apply -f persistentVolume.yaml 
    ```
    ![Peristent volume](assets/pv.png)

    - Create persistent volume Claim :
    ```bash
    kubectl apply -f persistentVolumeClaim.yaml 
    ```
    ![Peristent volume Claim](assets/pvc.png)

    - Create MongoDB deployment and service :
    ```bash
    kubectl apply -f mongodb.yaml 
    ```
    ![MongoDb](assets/mongo.png)

    - Create Redis deployment and service :
    > Note: Wait for 3-4 mins to get mongodb, redis pods and service should be up, otherwise backend-service will not connect.
    ```bash
    kubectl apply -f redis.yaml 
    ```
    ![Redis](assets/redis.png)

    - Create Backend deployment and service :
    ```bash
    kubectl apply -f backend.yaml 
    ```
    ![Backend](assets/backend.png)

    - Create Frontend deployment and service :
    ```bash
    kubectl apply -f frontend.yaml
    ```
    ![Frontend](assets/frontend.png)

#
17)  Check all deployments and services :
```bash 
kubectl get all
```
![all deployments and services](assets/all-deps.png)

18) Check logs for all the pods :
> Note: This is mandatory to ensure all pods and services are connected or not, if not then recreate deployments
```bash
kubectl logs <pod-name>
```

20) Navigate to chrome and access your application at 31000 port :
```bash
http://<your-workernode-publicip>:31000/
```
![App](assets/app.png)

#


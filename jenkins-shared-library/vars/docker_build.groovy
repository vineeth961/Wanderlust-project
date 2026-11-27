// registry = either an ECR registry host (<acct>.dkr.ecr.<region>.amazonaws.com)
//            or a Docker Hub namespace (your-username)
def call(String imageName, String imageTag, String registry) {
    sh "docker build -t ${registry}/${imageName}:${imageTag} ."
}

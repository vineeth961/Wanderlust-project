// ECR (registry contains ".amazonaws.com"): authenticates with the worker's IAM role and
// creates the repository on first push. Anything else is treated as a Docker Hub namespace and
// uses the Jenkins username/password credential with id "docker".
def call(String imageName, String imageTag, String registry) {
    if (registry.contains('.amazonaws.com')) {
        // host looks like <acct>.dkr.ecr.<region>.amazonaws.com
        def region = registry.tokenize('.')[3]
        sh """
            aws ecr describe-repositories --region ${region} --repository-names ${imageName} >/dev/null 2>&1 \\
              || aws ecr create-repository --region ${region} --repository-name ${imageName} >/dev/null
            aws ecr get-login-password --region ${region} | docker login --username AWS --password-stdin ${registry}
            docker push ${registry}/${imageName}:${imageTag}
        """
    } else {
        withCredentials([usernamePassword(credentialsId: 'docker', usernameVariable: 'DH_USER', passwordVariable: 'DH_PASS')]) {
            sh """
                echo "\$DH_PASS" | docker login -u "\$DH_USER" --password-stdin
                docker push ${registry}/${imageName}:${imageTag}
            """
        }
    }
}

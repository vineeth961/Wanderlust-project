@Library('Shared') _
pipeline {
    agent {label 'Node'}
    
    environment{
        SONAR_HOME  = tool "Sonar"
        AWS_REGION  = "ap-southeast-2"
        REGISTRY    = "667747482143.dkr.ecr.ap-southeast-2.amazonaws.com"
        // EC2 instance id of one EKS worker node (used by Automations/*.sh to look up its public IP)
        INSTANCE_ID = "i-07f84ac8c6292edf3"
    }
    
    parameters {
        string(name: 'FRONTEND_DOCKER_TAG', defaultValue: '', description: 'Setting docker image for latest push')
        string(name: 'BACKEND_DOCKER_TAG', defaultValue: '', description: 'Setting docker image for latest push')
    }
    
    stages {
        stage("Validate Parameters") {
            steps {
                script {
                    env.FRONTEND_TAG = env.FRONTEND_TAG?.trim() ? env.FRONTEND_TAG.trim() : "build-${BUILD_NUMBER}"
                    env.BACKEND_TAG = env.BACKEND_TAG?.trim() ? env.BACKEND_TAG.trim() : "build-${BUILD_NUMBER}"
                    echo "Frontend image tag: ${env.FRONTEND_TAG}"
                    echo "Backend image tag: ${env.BACKEND_TAG}"
                }
            }
        }
        stage("Workspace cleanup"){
            steps{
                script{
                    cleanWs()
                }
            }
        }
        
        stage('Git: Code Checkout') {
            steps {
                script{
                    code_checkout("https://github.com/vineeth961/Wanderlust-project.git","main")
                }
            }
        }
        
        stage("Check CD-only commit") {
            steps {
                script {
                    def changedFiles = sh(script: "git diff-tree --no-commit-id --name-only -r HEAD", returnStdout: true).trim().readLines()
                    if (changedFiles && changedFiles.every { it.startsWith("kubernetes/") }) {
                        env.SKIP_CI = "true"
                        currentBuild.result = "NOT_BUILT"
                        echo "Only Kubernetes manifests changed. Skipping CI."
                    }
                }
            }
        }

        stage("Trivy: Filesystem scan"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                    trivy_scan()
                }
            }
        }

        stage("OWASP: Dependency check"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                    owasp_dependency()
                }
            }
        }
        
        stage("SonarQube: Code Analysis"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                    sonarqube_analysis("Sonar","wanderlust","wanderlust")
                }
            }
        }
        
        stage("SonarQube: Code Quality Gates"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                    sonarqube_code_quality()
                }
            }
        }
        
        stage("Unit Tests"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                dir('backend'){
                    sh 'docker run --rm -v "$PWD":/src:ro node:21 sh -c "cp -r /src /tmp/app && cd /tmp/app && npm install && npx jest tests/unit --ci --forceExit"'
                }
                dir('frontend'){
                    sh 'docker run --rm -v "$PWD":/src:ro node:21 sh -c "cp -r /src /tmp/app && cd /tmp/app && npm install && npx jest App.test --ci"'
                }
            }
        }

        stage('Exporting environment variables') {
            when { expression { env.SKIP_CI != "true" } }
            parallel{
                stage("Backend env setup"){
                    steps {
                        script{
                            dir("Automations"){
                                sh "bash updatebackendnew.sh"
                            }
                            // JWT secret comes from a Jenkins "Secret text" credential (id: jwt-secret), never from git
                            withCredentials([string(credentialsId: 'jwt-secret', variable: 'JWT')]) {
                                sh '''sed -i "s|^JWT_SECRET=.*|JWT_SECRET=\\"${JWT}\\"|" backend/.env.docker'''
                            }
                        }
                    }
                }
                
                stage("Frontend env setup"){
                    steps {
                        script{
                            dir("Automations"){
                                sh "bash updatefrontendnew.sh"
                            }
                        }
                    }
                }
            }
        }
        
        stage("Docker: Build Images"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                        dir('backend'){
                            docker_build("wanderlust-backend-beta","${env.BACKEND_TAG}",env.REGISTRY)
                        }
                    
                        dir('frontend'){
                            docker_build("wanderlust-frontend-beta","${env.FRONTEND_TAG}",env.REGISTRY)
                        }
                }
            }
        }
        
        stage("Docker: Push to ECR"){
            when { expression { env.SKIP_CI != "true" } }
            steps{
                script{
                    docker_push("wanderlust-backend-beta","${env.BACKEND_TAG}",env.REGISTRY) 
                    docker_push("wanderlust-frontend-beta","${env.FRONTEND_TAG}",env.REGISTRY)
                }
            }
        }
    }
    post{
        success{
            archiveArtifacts artifacts: '*.xml', allowEmptyArchive: true, followSymlinks: false
            build job: "Wanderlust-CD", parameters: [
                string(name: 'FRONTEND_DOCKER_TAG', value: "${env.FRONTEND_TAG}"),
                string(name: 'BACKEND_DOCKER_TAG', value: "${env.BACKEND_TAG}")
            ]
        }
    }
}

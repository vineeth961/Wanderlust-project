// sonarServer = name of the SonarQube server in Manage Jenkins -> System
// Expects env.SONAR_HOME (set via `tool "Sonar"` in the Jenkinsfile).
def call(String sonarServer, String projectName, String projectKey) {
    withSonarQubeEnv(sonarServer) {
        sh "${env.SONAR_HOME}/bin/sonar-scanner -Dsonar.projectName=${projectName} -Dsonar.projectKey=${projectKey} -Dsonar.sources=."
    }
}

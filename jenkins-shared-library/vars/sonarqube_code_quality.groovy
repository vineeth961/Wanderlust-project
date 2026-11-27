// Needs the SonarQube webhook (Administration -> Configuration -> Webhooks) pointing at
// http://<jenkins>:8080/sonarqube-webhook/
def call() {
    timeout(time: 5, unit: 'MINUTES') {
        waitForQualityGate abortPipeline: false
    }
}

def call() {
    sh 'trivy fs . -o trivy-fs-report.txt'
}

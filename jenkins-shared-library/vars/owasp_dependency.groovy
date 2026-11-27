// Requires the "OWASP Dependency-Check" plugin and a tool installation named "dc"
// (Manage Jenkins -> Tools -> Dependency-Check installations).
def call() {
    dependencyCheck additionalArguments: '--scan ./ --disableYarnAudit --disableNodeAudit', odcInstallation: 'dc'
    dependencyCheckPublisher pattern: '**/dependency-check-report.xml'
}

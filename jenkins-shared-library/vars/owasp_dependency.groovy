// Requires a Dependency-Check tool named "dc" and (for working scans) a Jenkins
// "Secret text" credential with id "nvd-api-key" holding a free NVD API key.
// catchError keeps the pipeline going if this scan fails; the stage is marked unstable.
def call() {
    catchError(buildResult: 'SUCCESS', stageResult: 'UNSTABLE') {
        dependencyCheck additionalArguments: '--scan ./ --disableYarnAudit --disableNodeAudit', odcInstallation: 'dc', nvdCredentialsId: 'nvd-api-key'
        dependencyCheckPublisher pattern: '**/dependency-check-report.xml'
    }
}

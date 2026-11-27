# Jenkins shared library for Wanderlust

Push this folder's contents (the `vars/` directory must be at the **root** of the repo) to its own GitHub repo,
e.g. `vineeth961/Jenkins-Shared-Library`.

Then in Jenkins: **Manage Jenkins -> System -> Global Trusted Pipeline Libraries -> Add**
- Name: `Shared`  (the Jenkinsfiles use `@Library('Shared') _`)
- Default version: `main`
- Retrieval method: Modern SCM -> GitHub -> repository URL of the repo above

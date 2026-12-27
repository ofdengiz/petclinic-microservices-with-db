// Moves the version that runs in QA to staging. Started by a person.
pipeline {
    agent any
    options {
        timestamps()
        disableConcurrentBuilds()
        timeout(time: 1, unit: 'HOURS')
        skipDefaultCheckout()
    }
    environment {
        AWS_REGION = 'us-east-1'
        KUBECONFIG = "${env.WORKSPACE}/.kubeconfig"
    }
    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }
        stage('Deploy to Staging') {
            steps {
                sh '''
                    TAG=$(bash demo/aws/pipelines/version.sh petclinic)
                    echo "Promoting $TAG from QA to staging"
                    bash demo/aws/pipelines/deploy.sh petclinic-staging "$TAG"
                '''
            }
        }
        stage('Smoke Test') {
            steps {
                retry(12) {
                    sleep 10
                    sh 'bash demo/aws/pipelines/smoke-test.sh petclinic-staging'
                }
            }
        }
    }
}

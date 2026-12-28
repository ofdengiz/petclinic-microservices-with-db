// Moves the version that runs in QA to staging. Starts when petclinic-ci succeeds.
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
        stage('DAST Scan') {
            steps {
                sh 'bash demo/aws/pipelines/dast-scan.sh petclinic-staging'
            }
        }
    }
    // Production starts next and waits for a person to approve it.
    post {
        failure {
            sh 'bash demo/aws/pipelines/notify.sh'
        }
        success {
            build job: 'petclinic-prod', wait: false
        }
    }
}

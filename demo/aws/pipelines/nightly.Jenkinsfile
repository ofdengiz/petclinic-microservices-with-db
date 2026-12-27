// Every night: tests the version that runs in QA.
pipeline {
    agent any
    options {
        timestamps()
        disableConcurrentBuilds()
        timeout(time: 1, unit: 'HOURS')
        skipDefaultCheckout()
    }
    triggers {
        cron('H 2 * * *')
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
        stage('Show QA Version') {
            steps {
                sh 'bash demo/aws/pipelines/version.sh petclinic'
            }
        }
        stage('Smoke Test') {
            steps {
                sh 'bash demo/aws/pipelines/smoke-test.sh petclinic'
            }
        }
        stage('Regression Test') {
            steps {
                sh 'bash demo/aws/pipelines/regression-test.sh petclinic'
            }
        }
    }
    post {
        failure {
            sh 'bash demo/aws/pipelines/notify.sh'
        }
    }
}

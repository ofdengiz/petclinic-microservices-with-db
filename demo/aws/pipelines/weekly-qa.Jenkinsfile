// Every Sunday: starts all QA services from zero and tests them again.
pipeline {
    agent any
    options {
        timestamps()
        disableConcurrentBuilds()
        timeout(time: 1, unit: 'HOURS')
        skipDefaultCheckout()
    }
    triggers {
        cron('H 4 * * 0')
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
        stage('Restart QA Services') {
            steps {
                sh '''
                    TAG=$(bash demo/aws/pipelines/version.sh petclinic)
                    echo "Restarting QA on $TAG"
                    /usr/local/bin/kubectl rollout restart deployment -n petclinic -l app.kubernetes.io/part-of=petclinic-app
                    for s in config-server discovery-server customers-service visits-service vets-service api-gateway admin-server; do
                        /usr/local/bin/kubectl rollout status deployment/$s -n petclinic --timeout 5m
                    done
                '''
            }
        }
        stage('Smoke Test') {
            steps {
                retry(12) {
                    sleep 10
                    sh 'bash demo/aws/pipelines/smoke-test.sh petclinic'
                }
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

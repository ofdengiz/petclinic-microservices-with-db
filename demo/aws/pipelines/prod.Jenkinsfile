// Moves the version that runs in staging to production.
// Starts when petclinic-staging succeeds, then waits for an approval.
pipeline {
    agent any
    options {
        timestamps()
        disableConcurrentBuilds()
        timeout(time: 5, unit: 'HOURS')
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
        stage('Find Staging Version') {
            steps {
                script {
                    env.TAG = sh(script: 'bash demo/aws/pipelines/version.sh petclinic-staging', returnStdout: true).trim()
                }
            }
        }
        stage('Approve Production') {
            steps {
                input message: "Deploy ${env.TAG} to production?", ok: 'Approve'
            }
        }
        stage('Deploy to Production') {
            steps {
                sh 'bash demo/aws/pipelines/deploy.sh petclinic-prod "$TAG"'
            }
        }
        stage('Smoke Test') {
            steps {
                retry(12) {
                    sleep 10
                    sh 'bash demo/aws/pipelines/smoke-test.sh petclinic-prod'
                }
            }
        }
        stage('Deploy customers-service to ECS') {
            steps {
                sh '''
                    IMAGE="$ECR_REPO:customers-service-$TAG"
                    aws ecs describe-task-definition --region $AWS_REGION --task-definition petclinic-demo-customers --query taskDefinition --output json |
                      jq --arg image "$IMAGE" '
                        .containerDefinitions |= map(if .name == "customers-service" then .image = $image else . end)
                        | {family, networkMode, requiresCompatibilities, cpu, memory, executionRoleArn, containerDefinitions}' > task.json
                    TASK=$(aws ecs register-task-definition --region $AWS_REGION --cli-input-json file://task.json --query taskDefinition.taskDefinitionArn --output text)
                    aws ecs update-service --region $AWS_REGION --cluster petclinic-demo --service customers-service --task-definition "$TASK" --query service.serviceName --output text
                    aws ecs wait services-stable --region $AWS_REGION --cluster petclinic-demo --services customers-service
                    RUNNING=$(aws ecs describe-services --region $AWS_REGION --cluster petclinic-demo --services customers-service --query 'services[0].taskDefinition' --output text)
                    # The circuit breaker may have rolled back, so check what really runs.
                    [ "$RUNNING" = "$TASK" ] || { echo "Deployment was rolled back to $RUNNING"; exit 1; }
                    echo "Production now runs $IMAGE"
                '''
            }
        }
    }
    post {
        failure {
            sh 'bash demo/aws/pipelines/notify.sh'
        }
    }
}

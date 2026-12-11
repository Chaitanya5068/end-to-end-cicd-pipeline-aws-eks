pipeline {
    agent { label 'built-in' }

    options {
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
        buildDiscarder(logRotator(numToKeepStr: '10'))
        timeout(time: 60, unit: 'MINUTES')
    }

    triggers {
        pollSCM('H/5 * * * *')
    }

    environment {
        MAVEN_OPTS = '-Xmx512m'
        SONAR_SCANNER_JAVA_OPTS = '-Xmx512m'
        APP_NAME = 'devops-java-app'
        SONAR_PROJECT_KEY = 'devops-java-app'
    }

    stages {
        stage('Checkout') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Checkout' }
                deleteDir()
                checkout scm

                script {
                    def targets = sh(script: """python3 -c 'import json,re; c=json.load(open("/etc/devops/deployment.json")); keys=["aws_region","eks_cluster_name","ecr_repository_name","application_namespace"]; patterns=["[a-z]{2}-[a-z]+-[0-9]+","[A-Za-z0-9][A-Za-z0-9_-]{0,99}","[a-z0-9][a-z0-9._/-]{1,255}","[a-z0-9]([-a-z0-9]*[a-z0-9])?"]; assert all(re.fullmatch(p,c[k]) for k,p in zip(keys,patterns)), "Invalid deployment configuration"; print(" ".join(c[k] for k in keys))'""", returnStdout: true).trim().split(' ')
                    if (targets.size() != 4) {
                        error('Invalid Terraform deployment configuration')
                    }
                    env.AWS_REGION = targets[0]
                    env.AWS_DEFAULT_REGION = targets[0]
                    env.EKS_CLUSTER = targets[1]
                    env.ECR_REPOSITORY = targets[2]
                    env.NAMESPACE = targets[3]
                    env.PREVIOUS_REVISION = ''
                    env.PREVIOUS_IMAGE = ''

                    env.GIT_SHA = sh(
                        script: 'git rev-parse --short=12 HEAD',
                        returnStdout: true
                    ).trim()

                    env.IMAGE_TAG = sh(
                        script: 'printf "%s-%s-%s" "$GIT_SHA" "$BUILD_NUMBER" "$(cat /proc/sys/kernel/random/uuid | cut -c1-8)"',
                        returnStdout: true
                    ).trim()

                    env.APP_VERSION = env.IMAGE_TAG
                    env.KUBECONFIG = "${env.WORKSPACE}/.kube/config"
                    env.DOCKER_CONFIG = "${env.WORKSPACE}/.docker"
                }

                echo "Commit: ${env.GIT_SHA}"
                echo "Version: ${env.APP_VERSION}"
            }
        }

        stage('Environment Verification') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Environment Verification' }
                sh '''
                    set -eu

                    java -version
                    mvn -version
                    docker version
                    python3 -c 'import boto3; print(boto3.__version__)'
                    kubectl version --client
                    kustomize version
                    trivy --version
                    python3 --version

                    python3 scripts/aws-sdk.py identity Arn
                '''

                script {
                    env.AWS_ACCOUNT_ID = sh(
                        script: 'python3 scripts/aws-sdk.py identity Account',
                        returnStdout: true
                    ).trim()

                    env.ECR_REGISTRY = "${env.AWS_ACCOUNT_ID}.dkr.ecr.${env.AWS_REGION}.amazonaws.com"

                    env.IMAGE_URI = "${env.ECR_REGISTRY}/${env.ECR_REPOSITORY}:${env.IMAGE_TAG}"
                }
            }
        }

        stage('Maven Build and Test') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Maven Build and Test' }
                dir('application') {
                    sh 'mvn -B -ntp clean verify'
                }
            }

            post {
                always {
                    junit(
                        testResults: 'application/target/surefire-reports/*.xml',
                        allowEmptyResults: true
                    )
                }
            }
        }

        stage('SonarQube Analysis') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'SonarQube Analysis' }
                dir('application') {
                    withSonarQubeEnv('SonarQube') {
                        sh '''
                            mvn -B -ntp \
                                org.sonarsource.scanner.maven:sonar-maven-plugin:5.1.0.4751:sonar \
                                -Dsonar.projectKey="$SONAR_PROJECT_KEY" \
                                -Dsonar.projectName="DevOps Java Application" \
                                -Dsonar.projectVersion="$APP_VERSION"
                        '''
                    }
                }
            }
        }

        stage('Quality Gate') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Quality Gate' }
                timeout(time: 10, unit: 'MINUTES') {
                    script {
                        def qualityGate = waitForQualityGate(
                            abortPipeline: false,
                            webhookSecretId: 'sonarqube-webhook-secret'
                        )

                        if (qualityGate.status != 'OK') {
                            error("SonarQube Quality Gate failed: ${qualityGate.status}")
                        }
                    }
                }
            }
        }

        stage('Docker Build') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Docker Build' }
                sh '''
                    set -eu

                    mkdir -p "$DOCKER_CONFIG"

                    docker build \
                        --pull \
                        --no-cache \
                        --label "org.opencontainers.image.revision=$GIT_SHA" \
                        --label "org.opencontainers.image.version=$APP_VERSION" \
                        --tag "$IMAGE_URI" \
                        application
                '''
            }
        }

        stage('Trivy Security Scan') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Trivy Security Scan' }
                sh '''
                    trivy image \
                        --parallel 1 \
                        --scanners vuln \
                        --severity HIGH,CRITICAL \
                        --exit-code 1 \
                        --format table \
                        --output trivy-report.txt \
                        "$IMAGE_URI"
                '''
            }

            post {
                always {
                    archiveArtifacts(
                        artifacts: 'trivy-report.txt',
                        allowEmptyArchive: true
                    )
                }
            }
        }

        stage('Push Image to Amazon ECR') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Push Image to Amazon ECR' }
                sh '''#!/bin/bash
                    set -euo pipefail

                    python3 scripts/aws-sdk.py ecr-password "$ECR_REGISTRY" |
                    docker login \
                        --username AWS \
                        --password-stdin "$ECR_REGISTRY"

                    docker push "$IMAGE_URI"

                    python3 scripts/aws-sdk.py ecr-image "$ECR_REPOSITORY" "$IMAGE_TAG"
                '''
            }
        }

        stage('Prepare EKS Deployment') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Prepare EKS Deployment' }
                sh '''
                    set -eu

                    mkdir -p "$(dirname "$KUBECONFIG")"

                    python3 scripts/aws-sdk.py --region "$AWS_REGION" eks-config "$EKS_CLUSTER" "$KUBECONFIG"

                    kubectl auth can-i create deployments -n "$NAMESPACE"
                    kubectl auth can-i patch deployments -n "$NAMESPACE"
                '''

                script {
                    def existing = sh(
                        script: '''
                            kubectl get deployment "$APP_NAME" \
                                -n "$NAMESPACE" \
                                --ignore-not-found \
                                -o name
                        ''',
                        returnStdout: true
                    ).trim()

                    if (existing) {
                        sh '''
                            kubectl rollout status \
                                deployment/"$APP_NAME" \
                                -n "$NAMESPACE" \
                                --timeout=120s
                        '''

                        env.PREVIOUS_REVISION = sh(
                            script: '''
                                kubectl get deployment "$APP_NAME" \
                                    -n "$NAMESPACE" \
                                    -o jsonpath='{.metadata.annotations.deployment\\.kubernetes\\.io/revision}'
                            ''',
                            returnStdout: true
                        ).trim()

                        env.PREVIOUS_IMAGE = sh(
                            script: '''
                                kubectl get deployment "$APP_NAME" \
                                    -n "$NAMESPACE" \
                                    -o jsonpath='{.spec.template.spec.containers[0].image}'
                            ''',
                            returnStdout: true
                        ).trim()

                        echo "Previous revision: ${env.PREVIOUS_REVISION}"
                    } else {
                        echo 'First deployment. No rollback revision exists.'
                    }
                }
            }
        }

        stage('Deploy and Smoke Test') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Deploy and Smoke Test' }
                script {
                    try {
                        sh '''
                            bash scripts/deploy.sh \
                                "$IMAGE_URI" "$APP_VERSION"
                        '''

                        sh '''
                            bash scripts/smoke-test.sh \
                                "$APP_VERSION"
                        '''

                        sh '''
                            bash scripts/verify-alb.sh \
                                "$APP_VERSION"
                        '''
                    } catch (Exception deploymentError) {
                        echo 'Deployment or smoke testing failed.'

                        if (env.PREVIOUS_REVISION?.trim()) {
                            try {
                                def currentImage = sh(
                                    script: '''
                                        kubectl get deployment "$APP_NAME" \
                                            -n "$NAMESPACE" \
                                            -o jsonpath='{.spec.template.spec.containers[0].image}'
                                    ''',
                                    returnStdout: true
                                ).trim()

                                if (currentImage == env.IMAGE_URI &&
                                    currentImage != env.PREVIOUS_IMAGE) {

                                    echo "Rolling back to revision ${env.PREVIOUS_REVISION}"

                                    sh '''
                                        bash scripts/rollback.sh \
                                            "$PREVIOUS_REVISION"
                                    '''
                                } else {
                                    echo 'New image was not deployed. Rollback skipped.'
                                }
                            } catch (Exception rollbackError) {
                                echo "Rollback failed: ${rollbackError.message}"
                            }
                        } else {
                            echo 'No previous revision available.'
                        }

                        throw deploymentError
                    }
                }
            }
        }

        stage('Deployment Summary') {
            steps {
                script { env.LAST_PIPELINE_STAGE = 'Deployment Summary' }
                sh '''
                    kubectl get deployments,services,ingress,hpa \
                        -n "$NAMESPACE"

                    kubectl get pods \
                        -n "$NAMESPACE" \
                        -l "app=$APP_NAME" \
                        -o wide
                '''

                script {
                    env.APPLICATION_URL = sh(
                        script: '''kubectl --request-timeout=10s get ingress devops-java-app-ingress -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true''',
                        returnStdout: true
                    ).trim()
                }
                echo "Deployed image: ${env.IMAGE_URI}"
                echo "Application version: ${env.APP_VERSION}"
                // Archive only after deployment and smoke verification succeeded.
                catchError(buildResult: 'UNSTABLE', stageResult: 'FAILURE') {
                    sh 'timeout 300 python3 scripts/backup-release.py'
                }
            }
        }
    }

    post {
        success {
            echo 'CI/CD pipeline completed successfully.'
        }

        failure {
            echo 'CI/CD pipeline failed. Review the stage logs.'
        }

        always {
            script {
                if (fileExists('scripts/archive-build-reports.sh')) {
                    catchError(buildResult: 'UNSTABLE', stageResult: 'FAILURE') {
                        sh 'bash scripts/archive-build-reports.sh'
                    }
                }
            }
            sh '''
                if [ -n "${ECR_REGISTRY:-}" ]; then
                    docker logout "$ECR_REGISTRY" || true
                fi

                if [ -n "${IMAGE_URI:-}" ]; then
                    docker image rm "$IMAGE_URI" || true
                fi

                rm -rf "$WORKSPACE/.docker" "$WORKSPACE/.kube"
            '''

            echo 'Pipeline cleanup completed.'
        }

        cleanup {
            script {
                // Notify after report archival and other post actions determine final status.
                // Do not change the build result if email delivery fails.
                if (fileExists('scripts/notify.py')) {
                    withEnv(["PIPELINE_RESULT=${currentBuild.currentResult}"]) {
                        int notificationStatus = sh(
                            script: 'timeout 45 python3 scripts/notify.py',
                            returnStatus: true
                        )
                        if (notificationStatus != 0) {
                            echo 'WARNING: Pipeline email notification could not be published.'
                        }
                    }
                } else {
                    echo 'Notification helper unavailable (checkout may have failed).'
                }
            }
        }
    }
}

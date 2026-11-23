pipeline {
    agent { label 'rootless-docker' }

    options {
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Verify Rootless Docker') {
            steps {
                sh '''
                    /usr/bin/docker --context rootless info \
                    --format '{{json .SecurityOptions}}' | grep 'name=rootless'
                '''
            }
        }

        stage('Build Frontend') {
            steps {
                sh '''
                    /usr/bin/docker --context rootless build \
                    -t uvms-frontend:ci ./frontend
                '''
            }
        }

        stage('Build Backend') {
            steps {
                sh '''
                    /usr/bin/docker --context rootless build \
                    -t uvms-backend:ci ./backend
                '''
            }
        }

        stage('Check Backend') {
            steps {
                sh '''
                    /usr/bin/docker --context rootless run --rm \
                    --entrypoint node \
                    uvms-backend:ci --check server.js
                '''
            }
        }

        stage('Push to Docker Hub') {
            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'dockerhub-uvms',
                        usernameVariable: 'DOCKERHUB_USER',
                        passwordVariable: 'DOCKERHUB_TOKEN'
                    )
                ]) {
                    sh '''
                        set +x
                        set -eu

                        export DOCKER_CONFIG="$(mktemp -d)"
                        trap 'rm -rf "$DOCKER_CONFIG"' EXIT

                        printf '%s' "$DOCKERHUB_TOKEN" | \
                        /usr/bin/docker --context rootless login \
                        --username "$DOCKERHUB_USER" \
                        --password-stdin

                        FRONTEND="$DOCKERHUB_USER/uvms-frontend:build-$BUILD_NUMBER"
                        BACKEND="$DOCKERHUB_USER/uvms-backend:build-$BUILD_NUMBER"

                        /usr/bin/docker --context rootless tag \
                        uvms-frontend:ci "$FRONTEND"

                        /usr/bin/docker --context rootless tag \
                        uvms-backend:ci "$BACKEND"

                        /usr/bin/docker --context rootless push "$FRONTEND"
                        /usr/bin/docker --context rootless push "$BACKEND"
                    '''
                }
            }
        }
    }
}

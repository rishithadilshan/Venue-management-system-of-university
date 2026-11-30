pipeline {
    agent { label 'rootless-docker' }

    options {
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }

    stages {

        // STAGE 1: Checkout source code from GitHub
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        // STAGE 2: Verify Rootless Docker
        stage('Verify Rootless Docker') {
            steps {
                sh '''
                    set -eu

                    /usr/bin/docker --context rootless info \
                      --format '{{json .SecurityOptions}}' | grep 'name=rootless'
                '''
            }
        }

        // STAGE 3: Build frontend Docker image
        stage('Build Frontend') {
            steps {
                sh '''
                    set -eu

                    /usr/bin/docker --context rootless build \
                      -t uvms-frontend:ci ./frontend
                '''
            }
        }

        // STAGE 4: Build backend Docker image
        stage('Build Backend') {
            steps {
                sh '''
                    set -eu

                    /usr/bin/docker --context rootless build \
                      -t uvms-backend:ci ./backend
                '''
            }
        }

        // STAGE 5: Check backend JavaScript syntax
        stage('Check Backend') {
            steps {
                sh '''
                    set -eu

                    /usr/bin/docker --context rootless run --rm \
                      --entrypoint node \
                      uvms-backend:ci --check server.js
                '''
            }
        }

        // STAGE 6: Login and push images to Docker Hub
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

                        # Use the Rootless Docker socket directly.
                        # This avoids losing the rootless context when
                        # DOCKER_CONFIG points to a temporary directory.
                        unset DOCKER_CONTEXT
                        export DOCKER_HOST="unix:///run/user/$(id -u)/docker.sock"

                        # Keep Docker Hub login credentials temporary.
                        export DOCKER_CONFIG="$(mktemp -d)"
                        trap 'rm -rf "$DOCKER_CONFIG"' EXIT

                        # Verify that Docker is running in rootless mode.
                        /usr/bin/docker info \
                          --format '{{json .SecurityOptions}}' | grep -q 'name=rootless'

                        # Authenticate with Docker Hub.
                        printf '%s' "$DOCKERHUB_TOKEN" | \
                          /usr/bin/docker login \
                          --username "$DOCKERHUB_USER" \
                          --password-stdin

                        # Use the Jenkins build number as the image tag.
                        FRONTEND="$DOCKERHUB_USER/uvms-frontend:build-$BUILD_NUMBER"
                        BACKEND="$DOCKERHUB_USER/uvms-backend:build-$BUILD_NUMBER"

                        # Tag the images.
                        /usr/bin/docker tag uvms-frontend:ci "$FRONTEND"
                        /usr/bin/docker tag uvms-backend:ci "$BACKEND"

                        # Push the images to Docker Hub.
                        /usr/bin/docker push "$FRONTEND"
                        /usr/bin/docker push "$BACKEND"

                        echo "Both Docker images were pushed successfully."
                    '''
                }
            }
        }
    }

    post {
    success {
        echo 'UVMS CI pipeline completed successfully!'

        echo "Triggering deployment for build-${env.BUILD_NUMBER}"

        build job: 'uvms-cd',
            parameters: [
                string(
                    name: 'IMAGE_TAG',
                    value: "build-${env.BUILD_NUMBER}"
                )
            ],
            wait: false
    }

    failure {
        echo 'UVMS CI pipeline failed. Check the Console Output.'
    }
    }
}

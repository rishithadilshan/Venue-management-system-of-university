pipeline {
    agent { label 'rootless-docker' }

    options {
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }
    triggers {
        pollSCM('H/2 * * * *')
    }

    stages {

        // STAGE 1: Checkout source code
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        // Build and check Docker images using Ansible
        stage('Ansible CI') {
            steps {
                sh '''
                    set -eu

                    /usr/bin/ansible-playbook --version

                    /usr/bin/ansible-playbook \
                    -i localhost, \
                    ansible/playbooks/ci.yml --syntax-check

                    /usr/bin/ansible-playbook \
                    -i localhost, \
                    ansible/playbooks/ci.yml
                '''
            }
        }

        // STAGE 7: Push all three images to Docker Hub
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

                        # Configure rootless Docker
                        unset DOCKER_CONTEXT
                        export DOCKER_HOST="unix:///run/user/$(id -u)/docker.sock"

                        # Temporary Docker credentials
                        export DOCKER_CONFIG="$(mktemp -d)"
                        trap 'rm -rf "$DOCKER_CONFIG"' EXIT

                        # Verify rootless Docker
                        /usr/bin/docker info \
                          --format '{{json .SecurityOptions}}' | grep -q 'name=rootless'

                        # Login to Docker Hub
                        printf '%s' "$DOCKERHUB_TOKEN" | \
                          /usr/bin/docker login \
                          --username "$DOCKERHUB_USER" \
                          --password-stdin

                        # Define Docker image tags
                        FRONTEND="$DOCKERHUB_USER/uvms-frontend:build-$BUILD_NUMBER"
                        BACKEND="$DOCKERHUB_USER/uvms-backend:build-$BUILD_NUMBER"
                        DATABASE="$DOCKERHUB_USER/uvms-database:build-$BUILD_NUMBER"

                        # Tag all three images
                        /usr/bin/docker tag uvms-frontend:ci "$FRONTEND"
                        /usr/bin/docker tag uvms-backend:ci "$BACKEND"
                        /usr/bin/docker tag uvms-database:ci "$DATABASE"

                        # Push frontend
                        /usr/bin/docker push "$FRONTEND"

                        # Push backend
                        /usr/bin/docker push "$BACKEND"

                        # Push database
                        /usr/bin/docker push "$DATABASE"

                        echo "All three Docker images were pushed successfully."
                    '''
                }
            }
        }
    }

    post {
        success {
            echo 'UVMS CI pipeline completed successfully!'

            echo "Triggering deployment for build-${env.BUILD_NUMBER}"

            build job: 'uvms-cd-auto',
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
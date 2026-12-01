pipeline {
    agent {
        label 'rootless-docker'
    }

    options {
        timestamps()
    }

    environment {
        COMPOSE_PROJECT_NAME = 'venue-management-system-of-university'
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm

                echo 'UVMS source code checked out successfully.'
            }
        }

        stage('Check Project') {
            steps {
                sh '''
                    echo "===== PROJECT STRUCTURE ====="
                    ls -la

                    echo "===== CHECK DOCKER COMPOSE ====="
                    docker compose version

                    test -f docker-compose.yml
                    test -f backend/Dockerfile
                    test -f frontend/Dockerfile

                    echo "Project files verified."
                '''
            }
        }

        stage('Validate Docker Compose') {
            steps {
                sh '''
                    docker compose -f docker-compose.yml config -q
                    echo "Docker Compose configuration is valid."
                '''
            }
        }

        stage('Build Backend Image') {
            steps {
                sh '''
                    docker compose -f docker-compose.yml build backend
                '''
            }
        }

        stage('Build Frontend Image') {
            steps {
                sh '''
                    docker compose -f docker-compose.yml build frontend
                '''
            }
        }

        stage('Verify Docker Images') {
            steps {
                sh '''
                    echo "===== BACKEND IMAGE ====="
                    docker image inspect venue-management-system-of-university-backend

                    echo "===== FRONTEND IMAGE ====="
                    docker image inspect venue-management-system-of-university-frontend

                    echo "Both Docker images were built successfully."
                '''
            }
        }
    }

    post {
        success {
            echo 'UVMS CI pipeline completed successfully!'
        }

        failure {
            echo 'UVMS CI pipeline failed. Check the Jenkins console output.'
        }
    }
}
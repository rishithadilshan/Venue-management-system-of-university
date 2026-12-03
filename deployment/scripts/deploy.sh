#!/bin/bash

set -euo pipefail

# Arguments
EC2_HOST="$1"
SSH_KEY="$2"

REMOTE_USER="ubuntu"
REMOTE_DIR="/home/ubuntu/uvms"

# SSH configuration
SSH_OPTIONS=(
    -i "$SSH_KEY"
    -o StrictHostKeyChecking=accept-new
    -o ConnectTimeout=10
)

echo "======================================"
echo "       UVMS DEPLOYMENT STARTED"
echo "======================================"

# Wait for SSH
echo "Waiting for EC2 SSH connection..."

for i in {1..30}; do

    if ssh "${SSH_OPTIONS[@]}" \
        "$REMOTE_USER@$EC2_HOST" \
        "echo SSH connection successful" 2>/dev/null; then
        break
    fi

    if [ "$i" -eq 30 ]; then
        echo "ERROR: Unable to connect to EC2"
        exit 1
    fi

    sleep 10

done

# Wait for Docker installation
echo "Waiting for Docker installation..."

ssh "${SSH_OPTIONS[@]}" \
    "$REMOTE_USER@$EC2_HOST" \
    "cloud-init status --wait && \
     sudo systemctl is-active --quiet docker && \
     docker --version && \
     docker compose version"

# Create project archive
echo "Preparing UVMS source code..."

tar \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='.env' \
    --exclude='terraform.tfstate*' \
    --exclude='.terraform' \
    --exclude='deployment/terraform/.terraform' \
    -czf uvms-deployment.tar.gz .

# Create remote directory
ssh "${SSH_OPTIONS[@]}" \
    "$REMOTE_USER@$EC2_HOST" \
    "mkdir -p $REMOTE_DIR"

# Transfer source code
echo "Uploading UVMS source code..."

scp "${SSH_OPTIONS[@]}" \
    uvms-deployment.tar.gz \
    "$REMOTE_USER@$EC2_HOST:$REMOTE_DIR/"

# Deploy application
echo "Starting UVMS containers..."

ssh "${SSH_OPTIONS[@]}" \
    "$REMOTE_USER@$EC2_HOST" \
    "cd $REMOTE_DIR && \
     tar -xzf uvms-deployment.tar.gz && \
     sudo docker compose up -d --build"

# Show container status
echo "Checking container status..."

ssh "${SSH_OPTIONS[@]}" \
    "$REMOTE_USER@$EC2_HOST" \
    "cd $REMOTE_DIR && sudo docker compose ps"

# Cleanup
rm -f uvms-deployment.tar.gz

echo "======================================"
echo "       UVMS DEPLOYMENT COMPLETED"
echo "======================================"

echo "Application server: http://$EC2_HOST"
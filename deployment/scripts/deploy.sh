#!/bin/bash

set -euo pipefail

VM_IP="${1:?Azure VM IP required}"
SSH_KEY="${2:?SSH private key required}"
SSH_USERNAME="${3:?SSH username required}"

PROJECT_DIR="$(pwd)"
ARCHIVE="/tmp/uvms-deployment.tar.gz"

SSH_OPTIONS=(
    -i "$SSH_KEY"
    -o StrictHostKeyChecking=accept-new
    -o ConnectTimeout=10
)

echo "======================================"
echo "       UVMS AZURE DEPLOYMENT"
echo "======================================"

echo "Azure VM: $VM_IP"

# Check Docker Compose configuration

if [[ ! -f "$PROJECT_DIR/docker-compose.yml" &&
      ! -f "$PROJECT_DIR/compose.yaml" &&
      ! -f "$PROJECT_DIR/compose.yml" ]]; then
    echo "ERROR: Docker Compose file not found in repository root."
    exit 1
fi

# Wait for SSH

echo "Waiting for SSH connection..."

for attempt in $(seq 1 30); do
    if ssh "${SSH_OPTIONS[@]}" \
        "$SSH_USERNAME@$VM_IP" "echo SSH connected" 2>/dev/null; then
        break
    fi

    if [[ "$attempt" -eq 30 ]]; then
        echo "ERROR: Could not connect to Azure VM."
        exit 1
    fi

    echo "Waiting for SSH... ($attempt/30)"
    sleep 10
done

# Wait for cloud-init and Docker

echo "Waiting for Docker installation..."

ssh "${SSH_OPTIONS[@]}" "$SSH_USERNAME@$VM_IP" \
    'sudo cloud-init status --wait && sudo docker compose version'

# Create deployment archive

echo "Creating deployment archive..."

tar \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='*/node_modules' \
    --exclude='.env' \
    --exclude='*/.env' \
    --exclude='.terraform' \
    --exclude='*/.terraform' \
    --exclude='terraform.tfstate' \
    --exclude='terraform.tfstate.backup' \
    --exclude='tfplan' \
    --exclude='*.pem' \
    --exclude='*.key' \
    -czf "$ARCHIVE" \
    -C "$PROJECT_DIR" .

# Create remote deployment directory

ssh "${SSH_OPTIONS[@]}" "$SSH_USERNAME@$VM_IP" \
    'sudo mkdir -p /opt/uvms &&
     sudo chown -R "$USER":"$USER" /opt/uvms'

# Transfer archive

echo "Transferring project to Azure VM..."

scp "${SSH_OPTIONS[@]}" \
    "$ARCHIVE" \
    "$SSH_USERNAME@$VM_IP:/tmp/uvms-deployment.tar.gz"

# Extract and deploy

echo "Starting Docker Compose deployment..."

ssh "${SSH_OPTIONS[@]}" "$SSH_USERNAME@$VM_IP" <<'REMOTE'
set -eu

sudo tar -xzf /tmp/uvms-deployment.tar.gz -C /opt/uvms

cd /opt/uvms

sudo docker compose up -d --build --remove-orphans

echo "Docker containers:"
sudo docker compose ps

rm -f /tmp/uvms-deployment.tar.gz

REMOTE

rm -f "$ARCHIVE"

echo "======================================"
echo "       DEPLOYMENT COMPLETED"
echo "======================================"

echo "Application URL: http://${env.AZURE_VM_IP}:8080/"
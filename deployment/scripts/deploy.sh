#!/usr/bin/env bash

set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: $0 <azure-vm-host> <ssh-private-key> [remote-user]" >&2
    exit 2
fi

VM_HOST="$1"
SSH_KEY="$2"
REMOTE_USER="${3:-azureuser}"

if [[ ! "$REMOTE_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "ERROR: Invalid Linux VM username: $REMOTE_USER" >&2
    exit 2
fi

if [[ ! -r "$SSH_KEY" ]]; then
    echo "ERROR: SSH private key is missing or unreadable: $SSH_KEY" >&2
    exit 2
fi

REMOTE_DIR="/home/$REMOTE_USER/uvms"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
ARCHIVE="$(mktemp "${TMPDIR:-/tmp}/uvms-deployment.XXXXXX.tar.gz")"
trap 'rm -f "$ARCHIVE"' EXIT

SSH_OPTIONS=(
    -i "$SSH_KEY"
    -o BatchMode=yes
    -o IdentitiesOnly=yes
    -o StrictHostKeyChecking=accept-new
    -o ConnectTimeout=10
)

echo "Waiting for SSH on Azure VM $VM_HOST..."

CONNECTED=false
for attempt in {1..30}; do
    if ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$VM_HOST" true 2>/dev/null; then
        CONNECTED=true
        break
    fi

    if [[ "$attempt" -lt 30 ]]; then
        sleep 10
    fi
done

if [[ "$CONNECTED" != true ]]; then
    echo "ERROR: Could not connect to Azure VM $VM_HOST" >&2
    exit 1
fi

echo "Waiting for Docker on the VM..."
ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$VM_HOST" \
    'cloud-init status --wait &&
     sudo systemctl is-active --quiet docker &&
     sudo docker --version &&
     sudo docker compose version'

echo "Preparing application archive..."
tar -czf "$ARCHIVE" \
    -C "$REPO_ROOT" \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='.env' \
    --exclude='.env.*' \
    --exclude='.terraform' \
    --exclude='*.tfstate*' \
    --exclude='*.tfplan' \
    .

echo "Uploading application to the VM..."
ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$VM_HOST" \
    "mkdir -p '$REMOTE_DIR'"

scp "${SSH_OPTIONS[@]}" "$ARCHIVE" \
    "$REMOTE_USER@$VM_HOST:$REMOTE_DIR/uvms-deployment.tar.gz"

echo "Starting UVMS containers..."
ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$VM_HOST" \
    "cd '$REMOTE_DIR' &&
     tar -xzf uvms-deployment.tar.gz &&
     rm -f uvms-deployment.tar.gz &&
     sudo docker compose up -d --build &&
     sudo docker compose ps"

echo "Deployment completed."
echo "Application URL: http://$VM_HOST/"
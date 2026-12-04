#!/usr/bin/env bash
# Runs on the JENKINS agent (called by the pipeline).
#
#   deploy.sh <azure-vm-host> <ssh-private-key> <remote-user> [seed:true|false]
#
# Packs the repository, uploads it over SSH and runs configure-vm.sh on the VM.
set -euo pipefail

if [[ $# -lt 3 || $# -gt 4 ]]; then
    echo "Usage: $0 <azure-vm-host> <ssh-private-key> <remote-user> [seed:true|false]" >&2
    exit 2
fi

VM_HOST="$1"
SSH_KEY="$2"
REMOTE_USER="$3"
SEED="${4:-false}"

if [[ ! "$REMOTE_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "ERROR: Invalid Linux VM username: $REMOTE_USER" >&2
    exit 2
fi
if [[ ! -r "$SSH_KEY" ]]; then
    echo "ERROR: SSH private key is missing or unreadable: $SSH_KEY" >&2
    exit 2
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
ARCHIVE="$WORK_DIR/uvms-release.tar.gz"
REMOTE_TMP="/tmp/uvms-deploy"

# A fresh known_hosts per run: the VM can be recreated on the same IP, and the
# NSG already limits who can reach port 22.
SSH_OPTIONS=(
    -i "$SSH_KEY"
    -o BatchMode=yes
    -o IdentitiesOnly=yes
    -o StrictHostKeyChecking=accept-new
    -o UserKnownHostsFile="$WORK_DIR/known_hosts"
    -o ConnectTimeout=10
    -o ServerAliveInterval=15
)
remote() { ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$VM_HOST" "$@"; }

echo "Waiting for SSH on $VM_HOST..."
CONNECTED=false
for attempt in $(seq 1 30); do
    if remote true 2>/dev/null; then CONNECTED=true; break; fi
    sleep 10
done
if [[ "$CONNECTED" != true ]]; then
    echo "ERROR: Could not connect to $VM_HOST over SSH." >&2
    echo "       Check that the Jenkins public IP matches the NSG SSH rule." >&2
    exit 1
fi

echo "Waiting for cloud-init and Docker on the VM..."
remote 'cloud-init status --wait >/dev/null 2>&1 || true
        sudo systemctl is-active --quiet docker &&
        sudo docker --version &&
        sudo docker compose version'

echo "Preparing release archive..."
tar -czf "$ARCHIVE" \
    -C "$REPO_ROOT" \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='.env' \
    --exclude='.env.*' \
    --exclude='agent.jar' \
    --exclude='deployment/terraform' \
    --exclude='*.tfstate*' \
    --exclude='*.tfplan' \
    --exclude='tfplan' \
    .

echo "Uploading release..."
remote "rm -rf '$REMOTE_TMP' && mkdir -p '$REMOTE_TMP'"
scp "${SSH_OPTIONS[@]}" "$ARCHIVE" "$SCRIPT_DIR/configure-vm.sh" \
    "$REMOTE_USER@$VM_HOST:$REMOTE_TMP/"

echo "Starting UVMS on the VM..."
remote "bash '$REMOTE_TMP/configure-vm.sh' '$VM_HOST' '$REMOTE_TMP/uvms-release.tar.gz' '$SEED'; rc=\$?; rm -rf '$REMOTE_TMP'; exit \$rc"

echo "Deployment completed: http://$VM_HOST/"

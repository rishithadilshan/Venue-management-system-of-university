#!/usr/bin/env bash
# ONE-TIME SETUP - run on your LOCAL Ubuntu machine, NOT inside Jenkins.
#
# Why this exists: Jenkins cannot create its own first Azure credential. You
# authenticate once with `az login` (your own account, which must be Owner of
# the subscription) and this script then provisions everything Jenkins needs:
#
#   1. registers the Azure resource providers (needs subscription rights)
#   2. creates the application resource group and the Terraform-state group
#   3. creates a private, versioned storage account + container for the state
#   4. creates ONE service principal with least privilege:
#        - Contributor on the application resource group only
#        - Storage Blob Data Contributor on the state storage account only
#      (secret valid for 1 year; created only if it does not exist yet)
#   5. creates an SSH key pair for the VM if you do not have one yet
#   6. stores everything in Jenkins Credentials through the Jenkins REST API,
#      if JENKINS_URL / JENKINS_USER / JENKINS_API_TOKEN are exported
#
# It is idempotent: re-running reuses what exists and never creates duplicates.
#
#   ./azure-bootstrap.sh [--location centralindia] [--resource-group uvms-rg]
#   ./azure-bootstrap.sh --rotate     # new service principal secret (old one stops working)
#   ./azure-bootstrap.sh --revoke     # delete the service principal (kills Jenkins' Azure access)
set -euo pipefail

LOCATION="${AZURE_LOCATION:-centralindia}"
APP_RG="${AZURE_RESOURCE_GROUP:-uvms-rg}"
STATE_RG="${TFSTATE_RESOURCE_GROUP:-uvms-tfstate-rg}"
STATE_CONTAINER="${TFSTATE_CONTAINER:-tfstate}"
SP_NAME="${SP_NAME:-uvms-jenkins-terraform}"
SSH_KEY_PATH="${SSH_KEY_PATH:-$HOME/.ssh/uvms_azure_ed25519}"
SSH_USER="${VM_ADMIN_USERNAME:-azureuser}"
SECRET_FILE_DIR="$HOME/.uvms-azure"
MODE=setup
ASSUME_YES=false

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; }

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --location) LOCATION="${2:?}"; shift 2 ;;
            --resource-group) APP_RG="${2:?}"; shift 2 ;;
            --rotate) MODE=rotate; shift ;;
            --revoke) MODE=revoke; shift ;;
            --yes) ASSUME_YES=true; shift ;;
            -h|--help) usage; exit 0 ;;
            *) die "unknown option: $1" ;;
        esac
    done
}

# ----------------------------------------------------------------- Jenkins ---
# Secrets are passed through the environment (CRED_USER / CRED_SECRET) and a
# 0600 temp file, never on a command line, so they do not show up in `ps`.
build_cred_xml() { # <kind: string|userpass|ssh> <id> <description>
    python3 - "$1" "$2" "$3" <<'PY'
import os, sys
from xml.sax.saxutils import escape
kind, cid, desc = sys.argv[1:4]
user = escape(os.environ.get("CRED_USER", ""))
secret = escape(os.environ.get("CRED_SECRET", ""))
head = f"<scope>GLOBAL</scope><id>{escape(cid)}</id><description>{escape(desc)}</description>"
if kind == "string":
    print(f"<org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl>{head}"
          f"<secret>{secret}</secret></org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl>")
elif kind == "userpass":
    print(f"<com.cloudbees.plugins.credentials.impl.UsernamePasswordCredentialsImpl>{head}"
          f"<username>{user}</username><password>{secret}</password>"
          f"</com.cloudbees.plugins.credentials.impl.UsernamePasswordCredentialsImpl>")
elif kind == "ssh":
    src = "com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey"
    print(f"<{src}>{head}<username>{user}</username>"
          f'<privateKeySource class="{src}$DirectEntryPrivateKeySource">'
          f"<privateKey>{secret}</privateKey></privateKeySource></{src}>")
else:
    sys.exit("unknown credential kind")
PY
}

jenkins_setup_client() {
    : "${JENKINS_URL:?}" "${JENKINS_USER:?}" "${JENKINS_API_TOKEN:?}"
    JENKINS_URL="${JENKINS_URL%/}"
    TMP_J="$(mktemp -d)"; chmod 700 "$TMP_J"
    trap 'rm -rf "$TMP_J"' EXIT
    python3 - "$JENKINS_URL" > "$TMP_J/netrc" <<'PY'
import os, sys
from urllib.parse import urlparse
print(f"machine {urlparse(sys.argv[1]).hostname} login {os.environ['JENKINS_USER']} password {os.environ['JENKINS_API_TOKEN']}")
PY
    chmod 600 "$TMP_J/netrc"
    CRUMB_HEADER=()
    local crumb
    crumb=$(curl -sS --netrc-file "$TMP_J/netrc" -c "$TMP_J/cookies" \
        "$JENKINS_URL/crumbIssuer/api/json" 2>/dev/null \
        | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["crumbRequestField"]+": "+d["crumb"])' 2>/dev/null || true)
    [[ -n "$crumb" ]] && CRUMB_HEADER=(-H "$crumb")
    return 0
}

jcurl() { curl -sS --netrc-file "$TMP_J/netrc" -b "$TMP_J/cookies" "${CRUMB_HEADER[@]}" "$@"; }

# jenkins_upsert <kind> <id> <description> <create-only|update>
jenkins_upsert() {
    local kind="$1" id="$2" desc="$3" mode="${4:-create-only}"
    local base="$JENKINS_URL/credentials/store/system/domain/_" code
    code=$(jcurl -o /dev/null -w '%{http_code}' "$base/credential/$id/api/json" || echo 000)
    build_cred_xml "$kind" "$id" "$desc" > "$TMP_J/cred.xml"
    if [[ "$code" == 200 ]]; then
        if [[ "$mode" == update ]]; then
            code=$(jcurl -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/xml' \
                --data-binary "@$TMP_J/cred.xml" "$base/credential/$id/config.xml")
            [[ "$code" == 200 ]] || die "updating Jenkins credential '$id' failed (HTTP $code)"
            log "Jenkins credential '$id' updated"
        else
            log "Jenkins credential '$id' already exists - reused"
        fi
    else
        code=$(jcurl -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/xml' \
            --data-binary "@$TMP_J/cred.xml" "$base/createCredentials")
        [[ "$code" == 200 ]] || die "creating Jenkins credential '$id' failed (HTTP $code)"
        log "Jenkins credential '$id' created"
    fi
    rm -f "$TMP_J/cred.xml"
}

# ------------------------------------------------------------------- Azure ---
require_tools() {
    for t in az python3 ssh-keygen curl sha1sum; do
        command -v "$t" >/dev/null || die "required tool missing: $t (see deployment/README.md)"
    done
}

ensure_login() {
    az account show >/dev/null 2>&1 || die "not logged in. Run: az login"
    SUB_ID="$(az account show --query id -o tsv)"
    TENANT_ID="$(az account show --query tenantId -o tsv)"
    SA_NAME="${TFSTATE_STORAGE_ACCOUNT:-uvmstf$(printf '%s' "$SUB_ID" | sha1sum | cut -c1-10)}"
    log "Subscription: $(az account show --query name -o tsv)"
}

register_providers() {
    for ns in Microsoft.Compute Microsoft.Network Microsoft.Storage; do
        log "Registering provider $ns (no-op if already registered)"
        az provider register --namespace "$ns" --wait --only-show-errors
    done
}

ensure_group() { # <name>
    if [[ "$(az group exists --name "$1")" == true ]]; then
        log "Resource group '$1' exists - reused"
    else
        log "Creating resource group '$1' in $LOCATION"
        az group create --name "$1" --location "$LOCATION" \
            --tags Project=UVMS --only-show-errors -o none
    fi
}

ensure_state_storage() {
    if az storage account show -n "$SA_NAME" -g "$STATE_RG" >/dev/null 2>&1; then
        log "Storage account '$SA_NAME' exists - reused"
    else
        log "Creating storage account '$SA_NAME' for Terraform state"
        az storage account create -n "$SA_NAME" -g "$STATE_RG" -l "$LOCATION" \
            --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
            --allow-blob-public-access false --only-show-errors -o none
    fi
    az storage account blob-service-properties update --account-name "$SA_NAME" -g "$STATE_RG" \
        --enable-versioning true --enable-delete-retention true --delete-retention-days 7 \
        --only-show-errors -o none
    az storage container create --name "$STATE_CONTAINER" --account-name "$SA_NAME" \
        --auth-mode key --only-show-errors -o none
}

ensure_role() { # <appId> <role> <scope>
    local existing
    existing=$(az role assignment list --assignee "$1" --role "$2" --scope "$3" \
        --query '[0].id' -o tsv --only-show-errors 2>/dev/null || true)
    if [[ -n "$existing" ]]; then
        log "Role '$2' already assigned on $(basename "$3")"
        return
    fi
    for attempt in 1 2 3 4 5 6; do
        if az role assignment create --assignee "$1" --role "$2" --scope "$3" \
            --only-show-errors -o none 2>/dev/null; then
            log "Assigned role '$2' on $(basename "$3")"
            return
        fi
        sleep 10   # a new service principal can take a moment to replicate
    done
    die "could not assign role '$2' on $3"
}

ensure_service_principal() {
    local rg_scope="/subscriptions/$SUB_ID/resourceGroups/$APP_RG"
    local sa_scope="/subscriptions/$SUB_ID/resourceGroups/$STATE_RG/providers/Microsoft.Storage/storageAccounts/$SA_NAME"
    SP_SECRET=""
    SP_SECRET_CHANGED=false

    SP_APP_ID="$(az ad sp list --display-name "$SP_NAME" --query '[0].appId' -o tsv --only-show-errors 2>/dev/null || true)"

    if [[ -z "$SP_APP_ID" ]]; then
        log "Creating service principal '$SP_NAME' (Contributor on '$APP_RG' only)"
        local json
        json="$(az ad sp create-for-rbac --name "$SP_NAME" --role Contributor \
            --scopes "$rg_scope" --years 1 --only-show-errors -o json)" \
            || die "service principal creation failed. Azure for Students tenants sometimes block it - see README 'Troubleshooting'."
        SP_APP_ID="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["appId"])' "$json")"
        SP_SECRET="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["password"])' "$json")"
        SP_SECRET_CHANGED=true
        unset json
    elif [[ "$MODE" == rotate ]]; then
        log "Rotating the secret of '$SP_NAME' (the previous secret is invalidated)"
        SP_SECRET="$(az ad sp credential reset --id "$SP_APP_ID" --years 1 \
            --query password -o tsv --only-show-errors)"
        SP_SECRET_CHANGED=true
    else
        log "Service principal '$SP_NAME' exists - reused (its secret is not readable again)"
    fi

    ensure_role "$SP_APP_ID" "Contributor" "$rg_scope"
    ensure_role "$SP_APP_ID" "Storage Blob Data Contributor" "$sa_scope"
}

ensure_ssh_key() {
    if [[ -f "$SSH_KEY_PATH" ]]; then
        log "SSH key $SSH_KEY_PATH exists - reused"
    else
        log "Generating SSH key $SSH_KEY_PATH (no passphrase: Jenkins uses it unattended)"
        mkdir -p "$(dirname "$SSH_KEY_PATH")"
        ssh-keygen -t ed25519 -N '' -C 'uvms-jenkins' -f "$SSH_KEY_PATH" -q
    fi
}

provision_jenkins() {
    if [[ -z "${JENKINS_URL:-}" || -z "${JENKINS_USER:-}" || -z "${JENKINS_API_TOKEN:-}" ]]; then
        log "JENKINS_URL / JENKINS_USER / JENKINS_API_TOKEN not set - skipping automatic Jenkins setup"
        if [[ "$SP_SECRET_CHANGED" == true ]]; then
            umask 077; mkdir -p "$SECRET_FILE_DIR"
            printf '%s' "$SP_SECRET" > "$SECRET_FILE_DIR/sp-secret.txt"
            log "Service principal secret saved to $SECRET_FILE_DIR/sp-secret.txt (mode 600)."
            log "Add it to Jenkins as described in the README, then DELETE that file."
        fi
        return
    fi

    jenkins_setup_client
    CRED_USER="" CRED_SECRET="$TENANT_ID" jenkins_upsert string azure-tenant-id "Azure tenant ID" update
    CRED_USER="" CRED_SECRET="$SUB_ID" jenkins_upsert string azure-subscription-id "Azure subscription ID" update
    CRED_USER="" CRED_SECRET="$SA_NAME" jenkins_upsert string uvms-tfstate-storage-account "Terraform state storage account" update
    CRED_USER="$SSH_USER" CRED_SECRET="$(cat "$SSH_KEY_PATH")" \
        jenkins_upsert ssh uvms-azure-ssh-key "UVMS Azure VM SSH key" create-only

    if [[ "$SP_SECRET_CHANGED" == true ]]; then
        CRED_USER="$SP_APP_ID" CRED_SECRET="$SP_SECRET" \
            jenkins_upsert userpass azure-service-principal "UVMS Terraform service principal" update
    else
        local code
        code=$(jcurl -o /dev/null -w '%{http_code}' \
            "$JENKINS_URL/credentials/store/system/domain/_/credential/azure-service-principal/api/json" || echo 000)
        [[ "$code" == 200 ]] || die "service principal exists in Azure but not in Jenkins, and its secret cannot be read back. Re-run with --rotate."
        log "Jenkins credential 'azure-service-principal' already exists - reused"
    fi
}

revoke() {
    SP_APP_ID="$(az ad sp list --display-name "$SP_NAME" --query '[0].appId' -o tsv --only-show-errors 2>/dev/null || true)"
    [[ -n "$SP_APP_ID" ]] || { log "No service principal named '$SP_NAME' - nothing to revoke"; return; }
    if [[ "$ASSUME_YES" != true ]]; then
        read -r -p "Delete service principal '$SP_NAME' ($SP_APP_ID)? Jenkins will lose Azure access. [y/N] " ans
        [[ "$ans" == [yY] ]] || die "aborted"
    fi
    az ad app delete --id "$SP_APP_ID" --only-show-errors
    log "Service principal deleted; its role assignments are gone with it."
    log "Also delete the Jenkins credential 'azure-service-principal'."
}

main() {
    parse_args "$@"
    require_tools
    ensure_login
    if [[ "$MODE" == revoke ]]; then revoke; return; fi
    register_providers
    ensure_group "$APP_RG"
    ensure_group "$STATE_RG"
    ensure_state_storage
    ensure_service_principal
    ensure_ssh_key
    provision_jenkins
    unset SP_SECRET

    cat <<SUMMARY

Bootstrap finished (nothing below is secret):
  subscription id      : $SUB_ID
  tenant id            : $TENANT_ID
  application RG       : $APP_RG
  state RG / account   : $STATE_RG / $SA_NAME / container $STATE_CONTAINER
  service principal    : $SP_NAME (appId $SP_APP_ID)
  SSH key (private)    : $SSH_KEY_PATH
Next: create the Jenkins job (see deployment/README.md) and run it.
SUMMARY
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi

#!/usr/bin/env bash
# Runs ON THE AZURE VM (uploaded and started by deploy.sh).
#
#   configure-vm.sh <public-ip> <source-archive.tar.gz> [seed:true|false]
#
# - unpacks the new release into ~/uvms/src
# - creates ~/uvms/.env with generated secrets the FIRST time only
# - (re)builds and starts the production compose stack and waits until healthy
set -euo pipefail

PUBLIC_IP="${1:?usage: $0 <public-ip> <archive> [seed]}"
ARCHIVE="${2:?usage: $0 <public-ip> <archive> [seed]}"
SEED="${3:-false}"

APP_DIR="$HOME/uvms"
SRC_DIR="$APP_DIR/src"
ENV_FILE="$APP_DIR/.env"
COMPOSE_FILE="deployment/docker/docker-compose.prod.yml"

mkdir -p "$APP_DIR"
umask 077

# --- 1. Unpack the release (atomic swap, .env lives outside src) -------------
rm -rf "$SRC_DIR.new"
mkdir -p "$SRC_DIR.new"
tar -xzf "$ARCHIVE" -C "$SRC_DIR.new"
rm -f "$ARCHIVE"
rm -rf "$SRC_DIR.old"
[[ -d "$SRC_DIR" ]] && mv "$SRC_DIR" "$SRC_DIR.old"
mv "$SRC_DIR.new" "$SRC_DIR"
rm -rf "$SRC_DIR.old"

# --- 2. Secrets: generated once on the VM, never printed ---------------------
NEW_ENV=false
if [[ ! -f "$ENV_FILE" ]]; then
    NEW_ENV=true
    if sudo docker volume inspect uvms_mongodb_data >/dev/null 2>&1; then
        echo "ERROR: a MongoDB volume without authentication already exists on this VM." >&2
        echo "       MongoDB ignores new credentials for an existing data directory." >&2
        echo "       If the data can be discarded: sudo docker compose -p uvms down -v" >&2
        echo "       and run the pipeline again." >&2
        exit 1
    fi
    {
        echo "MONGO_ROOT_USERNAME=uvmsroot"
        echo "MONGO_ROOT_PASSWORD=$(openssl rand -hex 24)"
        echo "JWT_SECRET=$(openssl rand -hex 48)"
    } > "$ENV_FILE"
fi
chmod 600 "$ENV_FILE"

# CLIENT_URL follows the VM's public IP (not a secret); refresh it on every run.
grep -v '^CLIENT_URL=' "$ENV_FILE" > "$ENV_FILE.tmp" || true
echo "CLIENT_URL=http://$PUBLIC_IP:8080" >> "$ENV_FILE.tmp"
mv "$ENV_FILE.tmp" "$ENV_FILE"
chmod 600 "$ENV_FILE"

# --- 3. Build and start ------------------------------------------------------
cd "$SRC_DIR"
compose() {
    sudo docker compose --project-name uvms --env-file "$ENV_FILE" -f "$SRC_DIR/$COMPOSE_FILE" "$@"
}

compose config -q
if ! compose up -d --build --remove-orphans --wait --wait-timeout 300; then
    echo "ERROR: the stack did not become healthy. Container status:" >&2
    compose ps >&2 || true
    # The backend logs its Mongo connection string (including the password),
    # so mask credentials before anything is printed to the Jenkins log.
    for svc in mongodb backend frontend; do
        echo "----- last log lines: $svc -----" >&2
        compose logs --no-color --tail 25 "$svc" 2>&1 \
            | sed -E 's#(mongodb(\+srv)?://)[^@/[:space:]]+@#\1***:***@#g' >&2 || true
    done
    exit 1
fi

# --- 4. Optional first-time data (venues, time slots, demo accounts) ---------
if [[ "$SEED" == "true" ]]; then
    echo "Seeding database (output hidden: the seed script prints default passwords)..."
    compose exec -T backend npm run seed >/dev/null
    echo "Seed completed. CHANGE THE DEFAULT ACCOUNT PASSWORDS NOW."
fi

sudo docker image prune -f >/dev/null
compose ps
echo "VM deployment finished (new .env created: $NEW_ENV)."

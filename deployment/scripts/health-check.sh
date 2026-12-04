#!/usr/bin/env bash
# Runs on the JENKINS agent after deployment.
#
#   health-check.sh <host> [max-attempts]
#
# Uses only routes that already exist in the application:
#   GET  /                      -> 200  nginx serves the React frontend
#   POST /api/auth/login {}     -> 400  nginx proxies to the Express API
#   POST /api/auth/login (bad)  -> 401  the API queried MongoDB successfully
set -euo pipefail

HOST="${1:?usage: $0 <host> [max-attempts]}"
ATTEMPTS="${2:-30}"
BASE="http://$HOST:8080"

status() { curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$@" || echo 000; }

check_once() {
    local frontend api_validation db
    frontend=$(status "$BASE/")
    api_validation=$(status -X POST -H 'Content-Type: application/json' -d '{}' "$BASE/api/auth/login")
    db=$(status -X POST -H 'Content-Type: application/json' \
        -d '{"email":"healthcheck@invalid.local","password":"healthcheck-not-a-user"}' \
        "$BASE/api/auth/login")
    echo "frontend=$frontend api=$api_validation database=$db"
    [[ "$frontend" == 200 && "$api_validation" == 400 && "$db" == 401 ]]
}

for attempt in $(seq 1 "$ATTEMPTS"); do
    printf 'Attempt %s/%s: ' "$attempt" "$ATTEMPTS"
    if check_once; then
        echo "UVMS is healthy: frontend, API and database all respond."
        exit 0
    fi
    sleep 10
done

echo "ERROR: health check failed for $BASE" >&2
exit 1

#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# heartbeat is touched only on success; the healthcheck in deployment/silver.yml checks its age.
echo "[$(date)] silver loop starting, image built from commit ${GIT_SHA:-unknown}"
while true; do
    echo "[$(date)] Running silver..."
    if python3 silver.py; then
        touch heartbeat
    else
        echo "[$(date)] silver.py failed — see the log lines above, retrying next cycle."
    fi
    echo "[$(date)] Done. Sleeping 10s..."
    sleep 20
done

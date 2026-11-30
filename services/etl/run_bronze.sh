#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# adsb.lol allows 500 requests per UTC day and client IP, one every 173 s. 180 s gives 480
# a day and leaves 20 for manual checks. Override with BRONZE_SLEEP_SECONDS.
SLEEP_SECONDS="${BRONZE_SLEEP_SECONDS:-180}"

# heartbeat is touched only on success; the healthcheck in deployment/bronze.yml checks its
# age, so its window must exceed the sleep plus one run. bronze.py exits non-zero only when
# MongoDB or the environment fails, not when a single source fails.
echo "[$(date)] bronze loop starting, image built from commit ${GIT_SHA:-unknown}"
while true; do
    echo "[$(date)] Running bronze..."
    if python3 bronze.py; then
        touch heartbeat
    else
        echo "[$(date)] bronze.py failed — see the log lines above, retrying next cycle."
    fi
    echo "[$(date)] Done. Sleeping ${SLEEP_SECONDS}s..."
    sleep "$SLEEP_SECONDS"
done

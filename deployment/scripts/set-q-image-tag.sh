#!/usr/bin/env bash
# Sets IMAGE_TAG on every Q stack and redeploys them. Called by build-push.yml (deploy-q)
# and q-reset.yml; runs the same from a terminal.
#
# Required env: PORTAINER_URL, PORTAINER_API_KEY, PORTAINER_Q_ENDPOINT_ID and
# PORTAINER_Q_STACK_IDS (comma-separated). Stacks without IMAGE_TAG are skipped.
#
# Usage: set-q-image-tag.sh <tag>   e.g. set-q-image-tag.sh pr-42
set -euo pipefail

TAG="${1:?Usage: set-q-image-tag.sh <tag>}"
: "${PORTAINER_URL:?}" "${PORTAINER_API_KEY:?}" "${PORTAINER_Q_ENDPOINT_ID:?}"
# Back-compat: accept the old single-stack variable if the plural one is unset.
STACK_IDS="${PORTAINER_Q_STACK_IDS:-${PORTAINER_Q_STACK_ID:?PORTAINER_Q_STACK_IDS (or legacy PORTAINER_Q_STACK_ID) required}}"

TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

# Skip while the Q endpoint is down (status 2): each redeploy against it waits about 90 s
# in the deployment queue, production deploys included.
STATUS=$(curl -s -o "$TMPDIR/endpoint.json" -w "%{http_code}" \
  -A "curl/8.0" -H "X-API-Key: $PORTAINER_API_KEY" \
  "$PORTAINER_URL/api/endpoints/$PORTAINER_Q_ENDPOINT_ID")
if [ "$STATUS" != "200" ]; then
  echo "endpoint $PORTAINER_Q_ENDPOINT_ID: GET failed with HTTP $STATUS" >&2
  exit 1
fi
if [ "$(jq -r '.Status' "$TMPDIR/endpoint.json")" != "1" ]; then
  echo "::notice::Q endpoint $PORTAINER_Q_ENDPOINT_ID is down — nothing deployed to Q (IMAGE_TAG=$TAG not applied)."
  exit 0
fi

FAILED=0

IFS=',' read -ra IDS <<< "$STACK_IDS"
for ID in "${IDS[@]}"; do
  ID="${ID// /}"
  [ -z "$ID" ] && continue

  # git/redeploy replaces the whole Env array: read it, change one entry, send it back.
  STATUS=$(curl -s -o "$TMPDIR/stack.json" -w "%{http_code}" \
    -A "curl/8.0" -H "X-API-Key: $PORTAINER_API_KEY" \
    "$PORTAINER_URL/api/stacks/$ID")
  if [ "$STATUS" != "200" ]; then
    echo "stack $ID: GET failed with HTTP $STATUS" >&2
    FAILED=1
    continue
  fi

  NAME=$(jq -r '.Name' "$TMPDIR/stack.json")

  # Only stacks that declare IMAGE_TAG; a skip shows the id list has drifted.
  if ! jq -e '.Env | map(.name) | index("IMAGE_TAG")' "$TMPDIR/stack.json" >/dev/null; then
    echo "stack $ID ($NAME): no IMAGE_TAG in env — skipped" >&2
    continue
  fi

  NEW_ENV=$(jq --arg tag "$TAG" \
    '.Env | map(if .name == "IMAGE_TAG" then .value = $tag else . end)' \
    "$TMPDIR/stack.json")

  # PUT; POST returns 405.
  STATUS=$(curl -s -o "$TMPDIR/redeploy.json" -w "%{http_code}" \
    -A "curl/8.0" -H "X-API-Key: $PORTAINER_API_KEY" -H "Content-Type: application/json" \
    -X PUT "$PORTAINER_URL/api/stacks/$ID/git/redeploy?endpointId=$PORTAINER_Q_ENDPOINT_ID" \
    -d "{\"env\": $NEW_ENV, \"pullImage\": true}")
  if [ "$STATUS" != "200" ]; then
    echo "stack $ID ($NAME): redeploy failed with HTTP $STATUS" >&2
    FAILED=1
    continue
  fi

  echo "stack $ID ($NAME): redeployed with IMAGE_TAG=$TAG"
done

exit "$FAILED"

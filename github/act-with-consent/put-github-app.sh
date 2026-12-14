#!/usr/bin/env bash
# Tells OpenBao's OAuth app engine which GitHub App the grants are for. You are
# the operator here: the client secret goes to OpenBao, and nowhere else, not
# even Terraform's state.
#
#   ./put-github-app.sh
#
# It asks for the client ID, and for the client secret without showing it. Set
# GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET to skip the questions.
set -euo pipefail

cd "$(dirname "$0")"
mount=$(terraform output -raw grants_mount)

if [ -z "${GITHUB_CLIENT_ID:-}" ]; then
  read -rp "Client ID: " GITHUB_CLIENT_ID
fi
if [ -z "${GITHUB_CLIENT_SECRET:-}" ]; then
  read -rsp "Client secret: " GITHUB_CLIENT_SECRET
  echo
fi

# The secret goes through the environment of the container, so it never shows
# in a process list or in your shell history.
GITHUB_CLIENT_SECRET=$GITHUB_CLIENT_SECRET docker compose exec -T \
  -e GITHUB_CLIENT_SECRET -e BAO_TOKEN=root -e BAO_ADDR=http://127.0.0.1:8200 \
  openbao sh -c 'bao write '"$mount"'/servers/github provider=github client_id='"'$GITHUB_CLIENT_ID'"' client_secret="$GITHUB_CLIENT_SECRET"' >/dev/null
echo "OpenBao now takes grants for the GitHub App $GITHUB_CLIENT_ID"

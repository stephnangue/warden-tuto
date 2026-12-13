#!/usr/bin/env bash
# Stores an LLM platform key in OpenBao, where Warden reads it. You are the operator
# here: the key goes to OpenBao, and nowhere else.
#
#   ./put-key.sh agent coding-agent    the key only coding-agent may use
#   ./put-key.sh team platform         the key every agent of platform may use
#
# It asks for the key without showing it. Set LLM_API_KEY to skip the
# question.
set -euo pipefail

cd "$(dirname "$0")"
kind=${1:?usage: ./put-key.sh agent <name> | team <name>}
name=${2:?usage: ./put-key.sh agent <name> | team <name>}

case "$kind" in
  agent) outputs=agent_key_paths ;;
  team) outputs=team_key_paths ;;
  *) echo "the first argument is agent or team" >&2; exit 1 ;;
esac

path=$(terraform output -json "$outputs" | jq -er --arg n "$name" '.[$n]') || {
  echo "no $kind named $name" >&2
  exit 1
}

if [ -z "${LLM_API_KEY:-}" ]; then
  read -rsp "API key: " LLM_API_KEY
  echo
fi

# The key goes through the environment of the container, so it never shows in
# a process list or in your shell history.
LLM_API_KEY=$LLM_API_KEY docker compose exec -T -e LLM_API_KEY -e BAO_TOKEN=root -e BAO_ADDR=http://127.0.0.1:8200 \
  openbao sh -c 'bao kv put -mount=secret '"'$path'"' api_key="$LLM_API_KEY"' >/dev/null
echo "stored the key at secret/$path"

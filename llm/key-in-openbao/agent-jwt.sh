#!/usr/bin/env bash
# Stands in for the platform that gives an agent its identity, such as
# Kubernetes or GitHub Actions. The JWT names the agent, and its team.
#
#   ./agent-jwt.sh key            create the signing key, once
#   ./agent-jwt.sh coding-agent   print a JWT for coding-agent, valid 1 hour
set -euo pipefail

cd "$(dirname "$0")"
name=${1:?usage: ./agent-jwt.sh key | <agent name>}

if [ "$name" = key ]; then
  if [ -f agent.key ]; then
    echo "agent.key is already there"
    exit 0
  fi
  (umask 077 && openssl genrsa -out agent.key 2048 2>/dev/null)
  openssl rsa -in agent.key -pubout -out agent.pub.pem 2>/dev/null
  echo "created agent.key and agent.pub.pem"
  exit 0
fi

# The team of each agent: the platform knows it, and says so in the JWT.
case "$name" in
  coding-agent | review-agent) team=platform ;;
  data-agent) team=data ;;
  *) team=none ;;
esac

base64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

now=$(date +%s)
header=$(printf '{"alg":"RS256","typ":"JWT"}' | base64url)
claims=$(printf '{"iss":"https://agents.example.com","aud":"warden","sub":"%s","team":"%s","iat":%d,"nbf":%d,"exp":%d}' \
  "$name" "$team" "$now" "$now" "$((now + 3600))" | base64url)
signature=$(printf '%s.%s' "$header" "$claims" | openssl dgst -sha256 -sign agent.key -binary | base64url)

printf '%s.%s.%s\n' "$header" "$claims" "$signature"

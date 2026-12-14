#!/usr/bin/env bash
# Prints the ID token of the person signed in with sign-in.sh, valid 10
# minutes. The agent sends it with each request it makes for that person.
set -euo pipefail

cd "$(dirname "$0")"

if [ ! -f .person ]; then
  echo "Nobody is signed in: the person runs ./sign-in.sh first." >&2
  exit 1
fi
name=$(cat .person)

# The agent each person lets act for them.
case "$name" in
  alice | carol) agent=dev-agent ;;
  bob) agent=release-agent ;;
esac

base64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

now=$(date +%s)
header=$(printf '{"alg":"RS256","typ":"JWT"}' | base64url)
claims=$(printf '{"iss":"https://idp.example.com","aud":"warden","sub":"%s","may_act":{"sub":"%s"},"iat":%d,"nbf":%d,"exp":%d}' \
  "$name" "$agent" "$now" "$now" "$((now + 600))" | base64url)
signature=$(printf '%s.%s' "$header" "$claims" | openssl dgst -sha256 -sign person.key -binary | base64url)

printf '%s.%s.%s\n' "$header" "$claims" "$signature"

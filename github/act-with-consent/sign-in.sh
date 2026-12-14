#!/usr/bin/env bash
# Stands in for the identity provider people sign in with, such as Okta, Entra
# ID or Keycloak, and for the app they use the agent from. It remembers who is
# signed in, in .person; user-token.sh then prints their ID token.
#
#   ./sign-in.sh key      create the identity provider's signing key, once
#   ./sign-in.sh alice    sign alice in
#   ./sign-in.sh -out     sign out
#
# Each person's ID token says which agent they let act for them, in the claim
# may_act. Their identity provider keeps that choice:
#
#   alice   dev-agent
#   bob     release-agent
#   carol   dev-agent
set -euo pipefail

cd "$(dirname "$0")"
name=${1:?usage: ./sign-in.sh key | <person> | -out}

case "$name" in
  key)
    if [ -f person.key ]; then
      echo "person.key is already there"
      exit 0
    fi
    (umask 077 && openssl genrsa -out person.key 2048 2>/dev/null)
    openssl rsa -in person.key -pubout -out person.pub.pem 2>/dev/null
    echo "created person.key and person.pub.pem"
    ;;
  -out)
    rm -f .person
    echo "Signed out."
    ;;
  alice | bob | carol)
    echo "$name" >.person
    echo "Signed in as $name."
    ;;
  *)
    echo "nobody named $name: alice, bob or carol" >&2
    exit 1
    ;;
esac

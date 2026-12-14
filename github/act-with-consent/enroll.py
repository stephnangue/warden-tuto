#!/usr/bin/env python3
"""A person's one-time consent: they let the GitHub App act for them.

    ./enroll.py alice

Stands in for the page of your app where a person connects their GitHub
account. GitHub asks them to authorize the GitHub App; OpenBao's OAuth app
engine trades the code GitHub sends back for their tokens, and keeps the
refresh token, under the person's name. Warden is not involved: the consent is
between the person, GitHub and OpenBao.

The name is the join. It must be the person's ID, as their identity provider
gives it: the subject Warden signs for, which names the grant it reads.
"""
import json
import secrets
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
OPENBAO = "http://127.0.0.1:8200"
# The GitHub App's callback URL: they must be the same.
REDIRECT = "http://127.0.0.1:8765/callback"


def grants_mount():
    return subprocess.run(
        ["terraform", "output", "-raw", "grants_mount"],
        capture_output=True, text=True, check=True, cwd=HERE,
    ).stdout.strip()


def openbao(method, path, payload):
    request = urllib.request.Request(
        f"{OPENBAO}/v1/{path}", data=json.dumps(payload).encode(), method=method,
        headers={"X-Vault-Token": "root", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request) as response:
            body = response.read().decode()
            return json.loads(body) if body.strip() else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"OpenBao refused {method} {path} ({e.code}): {e.read().decode()[:300]}")


def wait_for_code(state):
    """Catches GitHub's redirect, and checks that it answers this request."""
    received = {}

    class Callback(BaseHTTPRequestHandler):
        def do_GET(self):
            query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if query.get("state") == [state] and "code" in query:
                received["code"] = query["code"][0]
                body = b"Done. You can close this tab."
            else:
                body = b"Consent failed: " + json.dumps(query).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    server = HTTPServer(("127.0.0.1", 8765), Callback)
    while "code" not in received:
        server.handle_request()
    return received["code"]


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: ./enroll.py <person>")
    person = sys.argv[1]
    mount = grants_mount()
    state = secrets.token_urlsafe(16)

    url = openbao("PUT", f"{mount}/auth-code-url", {
        "server": "github", "state": state, "redirect_url": REDIRECT,
    })["data"]["url"]
    print(f"Authorize the GitHub App as {person}, in the browser that opens.", file=sys.stderr)
    webbrowser.open(url)

    code = wait_for_code(state)
    openbao("PUT", f"{mount}/creds/{person}", {
        "server": "github", "code": code, "redirect_url": REDIRECT,
    })
    print(f"{person}'s grant is in OpenBao, at {mount}/creds/{person}.")


if __name__ == "__main__":
    main()

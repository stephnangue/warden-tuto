#!/usr/bin/env python3
"""Signs a person in to GitLab, and keeps their session in .session.json.

Stands in for the app the person uses the agent from, which would sign them in
the same way: the authorization code flow, with PKCE. user-token.py then gives
the agent the person's ID token, for as long as the session lasts.

  ./sign-in.py               opens the browser
  ./sign-in.py -no-browser   prints the address to open instead
  ./sign-in.py -out          signs the person out: deletes the session
"""
import base64
import hashlib
import http.server
import json
import os
import secrets
import ssl
import subprocess
import sys
import urllib.parse
import urllib.request
import webbrowser

HERE = os.path.dirname(os.path.abspath(__file__))
SESSION = os.path.join(HERE, ".session.json")
GITLAB = "https://localhost:8929"
REDIRECT = "http://localhost:8251/oidc/callback"
TLS = ssl.create_default_context(cafile=os.path.join(HERE, "ca", "ca.pem"))


def client_id():
    return subprocess.run(
        ["terraform", "output", "-raw", "oauth_application_id"],
        capture_output=True, text=True, check=True, cwd=HERE,
    ).stdout.strip()


def claims(id_token):
    payload = id_token.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))


def token_request(fields):
    """Calls GitLab's token endpoint and saves the session it answers with."""
    request = urllib.request.Request(f"{GITLAB}/oauth/token", data=urllib.parse.urlencode(fields).encode())
    with urllib.request.urlopen(request, context=TLS) as response:
        answer = json.load(response)
    session = {"client_id": fields["client_id"], "id_token": answer["id_token"], "refresh_token": answer["refresh_token"]}
    with open(os.open(SESSION, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(session, f)
    return session


def sign_in(open_browser):
    cid = client_id()
    verifier = secrets.token_urlsafe(48)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    url = f"{GITLAB}/oauth/authorize?" + urllib.parse.urlencode({
        "client_id": cid,
        "redirect_uri": REDIRECT,
        "response_type": "code",
        "scope": "openid profile",
        "state": state,
        "code_challenge": challenge,
        "code_challenge_method": "S256",
    })

    received = {}

    class Callback(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if query.get("state") == [state] and "code" in query:
                received["code"] = query["code"][0]
                body = b"Signed in. You can close this tab."
            else:
                body = b"Sign-in failed: " + json.dumps(query).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 8251), Callback)
    if open_browser:
        print("Sign in to GitLab in the browser that opens.", file=sys.stderr)
        webbrowser.open(url)
    else:
        print(f"Open this address, and sign in:\n\n  {url}\n", file=sys.stderr)
    while "code" not in received:
        server.handle_request()

    session = token_request({
        "grant_type": "authorization_code",
        "client_id": cid,
        "code": received["code"],
        "redirect_uri": REDIRECT,
        "code_verifier": verifier,
    })
    print(f"Signed in as {claims(session['id_token'])['preferred_username']}.")


if __name__ == "__main__":
    if "-out" in sys.argv:
        if os.path.exists(SESSION):
            os.remove(SESSION)
        print("Signed out.")
    else:
        sign_in(open_browser="-no-browser" not in sys.argv)

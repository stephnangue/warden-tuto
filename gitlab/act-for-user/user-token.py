#!/usr/bin/env python3
"""Prints the ID token of the person signed in with sign-in.py.

The agent sends it with each request it makes for that person. GitLab's ID
tokens last two minutes: when the one kept is about to expire, this asks GitLab
for a new one with the session's refresh token. It fails when nobody is signed
in, or when the session has ended.
"""
import importlib.util
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("signin", os.path.join(HERE, "sign-in.py"))
signin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(signin)

if not os.path.exists(signin.SESSION):
    sys.exit("Nobody is signed in: the person runs ./sign-in.py first.")

with open(signin.SESSION) as f:
    session = json.load(f)

if signin.claims(session["id_token"])["exp"] < time.time() + 30:
    try:
        session = signin.token_request({
            "grant_type": "refresh_token",
            "client_id": session["client_id"],
            "refresh_token": session["refresh_token"],
        })
    except Exception as e:
        sys.exit(f"The session has ended ({e}): the person runs ./sign-in.py again.")

print(session["id_token"])

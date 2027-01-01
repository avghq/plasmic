"""API part of the smoke test: CSRF token, sign-up, session, project creation.

Behind the panel's proxy requests arrive as https, so session cookies are Secure;
this script sends X-Forwarded-Proto: https and carries cookies by hand.
"""
import json
import sys
import urllib.request

BASE = "http://127.0.0.1:3004"
cookies = {}


def call(method, path, body=None, csrf=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Forwarded-Proto", "https")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    if csrf:
        req.add_header("X-CSRF-Token", csrf)
    if cookies:
        req.add_header("Cookie", "; ".join(f"{k}={v}" for k, v in cookies.items()))
    try:
        resp = urllib.request.urlopen(req, timeout=60)
    except urllib.error.HTTPError as e:
        resp = e
    for header in resp.headers.get_all("Set-Cookie") or []:
        name, _, rest = header.partition("=")
        cookies[name] = rest.split(";")[0]
    return resp.status, resp.read().decode()


failed = False


def check(name, ok, detail=""):
    global failed
    print(("ok: " if ok else "FAIL: ") + name + ("" if ok else f" {detail[:500]}"))
    failed = failed or not ok


status, text = call("GET", "/api/v1/auth/csrf")
csrf = json.loads(text)["csrf"]
check("csrf token", bool(csrf), text)

status, text = call(
    "POST",
    "/api/v1/auth/sign-up",
    {"email": "smoke@example.org", "password": "Sm0ke-Test-Passw0rd-xyz", "firstName": "Smoke", "lastName": "Test"},
    csrf,
)
print("sign-up response:", text[:300])
check("sign-up succeeds", '"status":true' in text.replace(" ", ""), text)

status, text = call("GET", "/api/v1/auth/self", csrf=csrf)
check("session works", "smoke@example.org" in text, text)

status, text = call("POST", "/api/v1/projects", {"name": "smoke"}, csrf)
print("create-project response:", status, text[:400])
check("project created", status == 200 and '"project"' in text, text)

sys.exit(1 if failed else 0)

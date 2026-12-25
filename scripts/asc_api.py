"""App Store Connect API を呼ぶための共通の部品（鍵は環境変数から読み、どこにも出さない）。"""
import json, os, time, base64, urllib.error, urllib.parse, urllib.request
import jwt

API = "https://api.appstoreconnect.apple.com"
BUNDLE = "com.seventhwell.ShizukaCamera"


def key_pem():
    raw = os.environ["ASC_KEY_P8_BASE64"].strip()
    return raw if "BEGIN PRIVATE KEY" in raw else base64.b64decode(raw).decode()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now - 30, "exp": now + 600, "aud": "appstoreconnect-v1"},
                      key_pem(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"})


def call(method, path, body=None, params=None):
    url = (path if path.startswith("http") else API + path) + ("?" + urllib.parse.urlencode(params) if params else "")
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            errs = json.loads(raw).get("errors", [])
            msg = " / ".join(f"{x.get('code')}: {x.get('detail') or x.get('title')}" for x in errs)
        except Exception:
            msg = raw[:300]
        return e.code, {"error": msg}


def app_id():
    return call("GET", "/v1/apps", params={"filter[bundleId]": BUNDLE})[1]["data"][0]["id"]

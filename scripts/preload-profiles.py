#!/usr/bin/env python3
"""TestFlight の archive の前に、App Store Connect にある署名用の設定ファイル（provisioning profile）を手元に置く。

Xcode 27.2 の自動署名（-allowProvisioningUpdates）で、ロック中の拡張（ExtensionKit の appex）の分だけ
毎回新しい設定ファイルを作り、作ったファイルを見つけられずに止まる（2026-12-10 の testflight の run 48599824173）。
すでに Apple にある有効なファイルを先に置いておけば、Xcode はそれを使う、という見込みで置く。
あわせて、各ファイルの種類と権限（entitlements）を表示して、原因を調べられるようにする。

runway の apple-testflight の pre_build から呼ぶ。鍵は runway が $RUNNER_TEMP/keys に書いたものを読む（中身は表示しない）。
"""
import base64, json, os, plistlib, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

import jwt  # runway の venv にある pyjwt

BUNDLE_IDS = sys.argv[1:]
API = "https://api.appstoreconnect.apple.com"
KEY_ID = os.environ["ASC_KEY_ID"].strip()
ISSUER = os.environ["ASC_ISSUER_ID"].strip()
KEY = open(os.path.join(os.environ["RUNNER_TEMP"], "keys", f"AuthKey_{KEY_ID}.p8")).read()
DIRS = [os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
        os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles")]


class _Retry(Exception):
    pass


def call(method, path, body=None, retry_ok=False):
    now = int(time.time())
    tok = jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, KEY,
                     algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(API + path, data=data, method=method,
                                 headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=150) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        if retry_ok and e.code >= 500:
            raise _Retry(f"HTTP {e.code}")
        print(f"{method} {path.split('?')[0]} -> HTTP {e.code}")
        print(e.read().decode(errors="replace")[:3000])
        sys.exit(1)


def get(path):
    # 読むだけの呼び出しは、時間切れや Apple 側の一時的な失敗（5xx）のときに待ってやり直す。
    # 2026-12-10 の testflight の run 48667823038 で、/v1/bundleIds が 2 回続けて 60 秒の時間切れになった。
    waits = [10, 30, 60]
    for attempt in range(len(waits) + 1):
        try:
            return call("GET", path, retry_ok=True)
        except (TimeoutError, urllib.error.URLError, _Retry) as e:
            if attempt == len(waits):
                print(f"GET {path.split('?')[0]} が {attempt + 1} 回とも失敗: {e}")
                sys.exit(1)
            print(f"GET {path.split('?')[0]} が失敗（{e}）。{waits[attempt]} 秒待ってやり直す")
            time.sleep(waits[attempt])


def decode(content):
    raw = base64.b64decode(content)
    out = subprocess.run(["security", "cms", "-D"], input=raw, capture_output=True, check=True).stdout
    return raw, plistlib.loads(out)


for d in DIRS:
    os.makedirs(d, exist_ok=True)

for bid in BUNDLE_IDS:
    q = urllib.parse.urlencode({"filter[identifier]": bid, "fields[bundleIds]": "identifier,platform,name", "limit": 20})
    ids = [b for b in get(f"/v1/bundleIds?{q}")["data"] if b["attributes"]["identifier"] == bid]
    if not ids:
        # 拡張の Bundle ID を登録する（runway の README「新しいアプリを足すとき」の 2 と同じ。名前は英数字と空白だけ）
        name = "ShizukaCamera " + bid.rsplit(".", 1)[-1]
        b = call("POST", "/v1/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": bid, "name": name, "platform": "UNIVERSAL"}}})["data"]
        print(f"{bid}: Bundle ID を登録した")
    else:
        b = ids[0]
    caps = get(f"/v1/bundleIds/{b['id']}/bundleIdCapabilities")["data"]
    print(f"{bid}: platform={b['attributes'].get('platform')} capabilities={[c['attributes'].get('capabilityType') for c in caps]}")
    profiles = get(f"/v1/bundleIds/{b['id']}/profiles?limit=200")["data"]
    for p in profiles:
        a = p["attributes"]
        line = f"  {a.get('uuid')} {a.get('profileType')} {a.get('profileState')} {a.get('name')!r}"
        if a.get("profileState") != "ACTIVE" or not a.get("profileContent"):
            print(line + "（使わない）")
            continue
        raw, info = decode(a["profileContent"])
        ent = info.get("Entitlements", {})
        print(line + f" entitlements={sorted(ent.keys())}")
        for d in DIRS:
            with open(os.path.join(d, f"{info['UUID']}.mobileprovision"), "wb") as f:
                f.write(raw)

#!/usr/bin/env python3
"""TestFlight の archive の前に、App Store Connect にある署名用の設定ファイル（provisioning profile）を手元に置く。

Xcode 27.2 の自動署名（-allowProvisioningUpdates）で、ロック中の拡張（ExtensionKit の appex）の分だけ
毎回新しい設定ファイルを作り、作ったファイルを見つけられずに止まる（2026-12-10 の testflight の run 48599824173）。
すでに Apple にある有効なファイルを先に置いておけば、Xcode はそれを使う、という見込みで置く。
あわせて、各ファイルの種類と権限（entitlements）を表示して、原因を調べられるようにする。

runway の apple-testflight の pre_build から呼ぶ。鍵は runway が $RUNNER_TEMP/keys に書いたものを読む（中身は表示しない）。
"""
import base64, json, os, plistlib, subprocess, sys, time, urllib.parse, urllib.request

import jwt  # runway の venv にある pyjwt

BUNDLE_IDS = sys.argv[1:]
API = "https://api.appstoreconnect.apple.com"
KEY_ID = os.environ["ASC_KEY_ID"].strip()
ISSUER = os.environ["ASC_ISSUER_ID"].strip()
KEY = open(os.path.join(os.environ["RUNNER_TEMP"], "keys", f"AuthKey_{KEY_ID}.p8")).read()
DIRS = [os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
        os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles")]


def get(path):
    now = int(time.time())
    tok = jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, KEY,
                     algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
    req = urllib.request.Request(API + path, headers={"Authorization": f"Bearer {tok}"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read())


def decode(content):
    raw = base64.b64decode(content)
    out = subprocess.run(["security", "cms", "-D"], input=raw, capture_output=True, check=True).stdout
    return raw, plistlib.loads(out)


for d in DIRS:
    os.makedirs(d, exist_ok=True)

for bid in BUNDLE_IDS:
    q = urllib.parse.urlencode({"filter[identifier]": bid, "limit": 200})
    ids = [b for b in get(f"/v1/bundleIds?{q}")["data"] if b["attributes"]["identifier"] == bid]
    if not ids:
        print(f"{bid}: Bundle ID が未登録（Xcode が登録する）")
        continue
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

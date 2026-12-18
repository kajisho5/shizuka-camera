#!/usr/bin/env python3
"""App Store Connect で、新しいビルドの処理と TestFlight での配信の状態を出す（個人の情報は出さない）。
資料：https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds
      https://developer.apple.com/documentation/appstoreconnectapi/buildbetadetail
"""
import json, os, sys, time, base64, urllib.error, urllib.parse, urllib.request
import jwt

BUNDLE = "com.seventhwell.ShizukaCamera"
API = "https://api.appstoreconnect.apple.com"


def key_pem():
    raw = os.environ["ASC_KEY_P8_BASE64"].strip()
    return raw if "BEGIN PRIVATE KEY" in raw else base64.b64decode(raw).decode()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                      key_pem(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"})


def get(path, params=None):
    url = API + path + ("?" + urllib.parse.urlencode(params) if params else "")
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token()})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


app = get("/v1/apps", {"filter[bundleId]": BUNDLE})["data"][0]["id"]
builds = get("/v1/builds", {"filter[app]": app, "sort": "-uploadedDate", "limit": 4,
                            "include": "buildBetaDetail,betaGroups"})
inc = {(i["type"], i["id"]): i for i in builds.get("included", [])}
for b in builds["data"]:
    a = b["attributes"]
    det = b["relationships"].get("buildBetaDetail", {}).get("data")
    d = inc.get(("buildBetaDetails", det["id"]), {}).get("attributes", {}) if det else {}
    groups = [inc.get(("betaGroups", g["id"]), {}).get("attributes", {}).get("name", "?")
              for g in (b["relationships"].get("betaGroups", {}).get("data") or [])]
    print(f"ビルド {a.get('version')}: 処理={a.get('processingState')} 期限切れ={a.get('expired')} "
          f"暗号の申告={a.get('usesNonExemptEncryption')} 内部テスト={d.get('internalBuildState')} "
          f"外部テスト={d.get('externalBuildState')} 送ったグループ={groups} 送った日時={a.get('uploadedDate')}")
    icon = a.get("iconAssetToken") or {}
    print(f"  アイコン：{'入っている（' + str(icon.get('width')) + '×' + str(icon.get('height')) + '）' if icon.get('templateUrl') else '入っていない'}")


def post(path, body):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode(), method="POST",
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read().decode()[:500]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:800]


# いちばん新しいビルドが、まだどのグループにも入っていなければ、内部テストのグループに入れる
# （「すべてのビルドを自動で配る」グループには手で入れられないので、状態だけ出す）
latest = builds["data"][0]
lid = latest["id"]
detail = get(f"/v1/builds/{lid}/buildBetaDetail")["data"]["attributes"]
print(f"ビルド {latest['attributes']['version']} の TestFlight の詳しい状態: 内部={detail.get('internalBuildState')} 外部={detail.get('externalBuildState')} 自動通知={detail.get('autoNotifyEnabled')}")
if not (latest["relationships"].get("betaGroups", {}).get("data")):
    for g in get("/v1/betaGroups", {"filter[app]": app})["data"]:
        ga = g["attributes"]
        if not ga.get("isInternalGroup"):
            continue
        print(f"グループ {ga.get('name')}: すべてのビルドを配る={ga.get('hasAccessToAllBuilds')}")
        if not ga.get("hasAccessToAllBuilds"):
            st, txt = post(f"/v1/betaGroups/{g['id']}/relationships/builds", {"data": [{"type": "builds", "id": lid}]})
            print(f"  入れた結果: HTTP {st} {txt}")

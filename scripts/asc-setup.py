#!/usr/bin/env python3
"""App Store Connect の基本の設定を入れる（名前・プライバシーポリシーの URL・価格・出す国）。
setup-request.txt に 1 行足して push すると、Actions の asc-setup が動かす。鍵と個人の情報は出さない。
資料：
  名前など   https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-appinfolocalizations-_id_
  価格の段階 https://developer.apple.com/documentation/appstoreconnectapi/get-v1-apps-_id_-apppricepoints
  価格       https://developer.apple.com/documentation/appstoreconnectapi/post-v1-apppriceschedules
  出す国     https://developer.apple.com/documentation/appstoreconnectapi/post-v2-appavailabilities
Mac（Apple シリコン）と Vision Pro での配信は、この API に項目が無いので、ここでは変えない。
"""
import json, os, sys, time, base64, urllib.error, urllib.parse, urllib.request
import jwt

BUNDLE = "com.seventhwell.ShizukaCamera"
API = "https://api.appstoreconnect.apple.com"
NAME = {"ja": "Sotto カメラ", "en-US": "Sotto Camera"}
PRIVACY = {"ja": "https://shizuka-camera.seventh-well.com/privacy",
           "en-US": "https://shizuka-camera.seventh-well.com/en/privacy"}
PRICE_JPY = 1000          # 目安。いちばん近い価格の段階を選ぶ
TERRITORIES = ["JPN"]     # 出す国・地域（最初は日本だけ。あとで増やせる）


def key_pem():
    raw = os.environ["ASC_KEY_P8_BASE64"].strip()
    return raw if "BEGIN PRIVATE KEY" in raw else base64.b64decode(raw).decode()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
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


ok = True
ONLY = os.environ.get("ASC_SETUP_ONLY", "")
st, r = call("GET", "/v1/apps", params={"filter[bundleId]": BUNDLE})
app = r["data"][0]
app_id = app["id"]
print(f"アプリ：いまの名前={app['attributes'].get('name')} 主な言語={app['attributes'].get('primaryLocale')}")

if ONLY != "territories":
    # 1. 名前とプライバシーポリシーの URL（編集できる App 情報に入れる）
    st, r = call("GET", f"/v1/apps/{app_id}/appInfos", params={"include": "appInfoLocalizations"})
    infos = r.get("data", [])
    editable = [i for i in infos if i["attributes"].get("state") not in ("READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO")] or infos
    info = editable[0]
    print(f"App 情報：状態={info['attributes'].get('state')}")
    locs = {i["attributes"]["locale"]: i for i in r.get("included", []) if i["type"] == "appInfoLocalizations"
            and any(x["id"] == i["id"] for x in info["relationships"]["appInfoLocalizations"]["data"])}
    print(f"  言語：{sorted(locs)}")
    for loc, name in NAME.items():
        attrs = {"name": name, "privacyPolicyUrl": PRIVACY[loc]}
        if loc in locs:
            st, res = call("PATCH", f"/v1/appInfoLocalizations/{locs[loc]['id']}",
                           {"data": {"type": "appInfoLocalizations", "id": locs[loc]["id"], "attributes": attrs}})
        else:
            st, res = call("POST", "/v1/appInfoLocalizations",
                           {"data": {"type": "appInfoLocalizations", "attributes": {"locale": loc, **attrs},
                                     "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}})
        good = st in (200, 201)
        ok &= good
        print(f"  {loc}：名前「{name}」 → {'できた' if good else '失敗 ' + str(st) + ' ' + res.get('error', '')}")

    # 2. 価格（日本を基準にして、いちばん近い段階）
    points, url, params = [], f"/v1/apps/{app_id}/appPricePoints", {"filter[territory]": "JPN", "limit": 200}
    while url:
        st, r = call("GET", url, params=params)
        if st != 200:
            print(f"価格の段階を読めない：{st} {r.get('error', '')}")
            break
        points += r["data"]
        url, params = r.get("links", {}).get("next"), None
    if points:
        best = min(points, key=lambda p: abs(float(p["attributes"]["customerPrice"]) - PRICE_JPY))
        price = best["attributes"]["customerPrice"]
        body = {"data": {"type": "appPriceSchedules", "relationships": {
                    "app": {"data": {"type": "apps", "id": app_id}},
                    "baseTerritory": {"data": {"type": "territories", "id": "JPN"}},
                    "manualPrices": {"data": [{"type": "appPrices", "id": "${price1}"}]}}},
                "included": [{"type": "appPrices", "id": "${price1}", "attributes": {"startDate": None},
                              "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": best["id"]}}}}]}
        st, res = call("POST", "/v1/appPriceSchedules", body)
        good = st in (200, 201)
        ok &= good
        print(f"価格：{price} 円 → {'できた' if good else '失敗 ' + str(st) + ' ' + res.get('error', '')}")
    else:
        ok = False

# 3. 出す国・地域（全部の国・地域を「出す／出さない」で並べて送る決まり）
terr, url, params = [], "/v1/territories", {"limit": 200}
while url:
    st, r = call("GET", url, params=params)
    if st != 200:
        print(f"国・地域の一覧を読めない：{st} {r.get('error', '')}")
        terr = []
        break
    terr += [t["id"] for t in r["data"]]
    url, params = r.get("links", {}).get("next"), None
if terr:
    body = {"data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": False},
                     "relationships": {"app": {"data": {"type": "apps", "id": app_id}},
                                       "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": f"${{t{i}}}"}
                                                                            for i, _ in enumerate(terr)]}}},
            "included": [{"type": "territoryAvailabilities", "id": f"${{t{i}}}", "attributes": {"available": t in TERRITORIES},
                          "relationships": {"territory": {"data": {"type": "territories", "id": t}}}}
                         for i, t in enumerate(terr)]}
    st, res = call("POST", "/v2/appAvailabilities", body)
    good = st in (200, 201)
    ok &= good
    print(f"出す国：{TERRITORIES}（全 {len(terr)} のうち）、新しい国には自動で出さない → "
          f"{'できた' if good else '失敗 ' + str(st) + ' ' + res.get('error', '')[:400]}")
else:
    ok = False

print("まとめ：" + ("全部できた" if ok else "できなかったものがある（上を見る）"))

#!/usr/bin/env python3
"""審査に出す前に、App Store Connect に何が入っていて何が足りないかを出す（読むだけ。個人の情報と鍵は出さない）。
資料：https://developer.apple.com/documentation/appstoreconnectapi/app-store-versions
      https://developer.apple.com/documentation/appstoreconnectapi/app-screenshot-sets
      https://developer.apple.com/documentation/appstoreconnectapi/app-store-review-details
"""
import base64, json
from asc_api import call, app_id

missing = []


def need(ok, text):
    if not ok:
        missing.append(text)


app = app_id()

st, vs = call("GET", f"/v1/apps/{app}/appStoreVersions",
              params={"filter[platform]": "IOS", "limit": 5, "include": "build,appStoreReviewDetail"})
if st != 200:
    raise SystemExit(f"バージョンを読めない：{st} {vs.get('error', '')}")
inc = {(i["type"], i["id"]): i for i in vs.get("included", [])}
if not vs["data"]:
    raise SystemExit("iOS のバージョンが 1 つも無い")
ver = vs["data"][0]
va = ver["attributes"]
print(f"バージョン {va.get('versionString')}：状態={va.get('appStoreState')} 公開の方法={va.get('releaseType')} 著作権={'あり' if va.get('copyright') else 'なし'}")
need(va.get("copyright"), "著作権の表記")

b = (ver["relationships"].get("build") or {}).get("data")
if b:
    ba = inc.get(("builds", b["id"]), {}).get("attributes", {})
    print(f"選んであるビルド：{ba.get('version')}（処理={ba.get('processingState')} 期限切れ={ba.get('expired')}）")
else:
    print("選んであるビルド：なし")
need(b, "提出するビルドを選ぶ")

r = (ver["relationships"].get("appStoreReviewDetail") or {}).get("data")
ra = inc.get(("appStoreReviewDetails", r["id"]), {}).get("attributes", {}) if r else {}
contact = all(ra.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail"))
print(f"審査の連絡先：{'入っている' if contact else 'まだ'}　審査へのメモ：{'あり' if ra.get('notes') else 'なし'}　デモ用アカウント：{'要る' if ra.get('demoAccountRequired') else '不要'}")
need(contact, "審査の連絡先（名前・電話・メール）")
need(ra.get("notes"), "審査へのメモ")

st, ls = call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations", params={"limit": 50})
if st != 200:
    raise SystemExit(f"言語ごとの文面を読めない：{st} {ls.get('error', '')}")
for loc in ls["data"]:
    la = loc["attributes"]
    name = la.get("locale")
    filled = {k: bool(la.get(k)) for k in ("description", "keywords", "supportUrl", "promotionalText", "marketingUrl")}
    print(f"[{name}] 説明={filled['description']} キーワード={filled['keywords']} サポート URL={filled['supportUrl']} "
          f"プロモーション={filled['promotionalText']} マーケティング URL={filled['marketingUrl']}")
    for k, label in (("description", "説明"), ("keywords", "キーワード"), ("supportUrl", "サポート URL")):
        need(filled[k], f"{name} の{label}")
    st, ss = call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",
                  params={"include": "appScreenshots", "limit": 50})
    if st != 200:
        print(f"  スクリーンショットを読めない：{st} {ss.get('error', '')}")
        missing.append(f"{name} のスクリーンショット（読めなかった）")
        continue
    sets = {}
    for s in ss["data"]:
        n = len((s["relationships"].get("appScreenshots") or {}).get("data") or [])
        sets[s["attributes"].get("screenshotDisplayType")] = n
    print(f"  スクリーンショット：{sets if sets else 'なし'}")
    need(any(n > 0 for t, n in sets.items() if t and t.startswith("APP_IPHONE")), f"{name} の iPhone のスクリーンショット")

st, info = call("GET", f"/v1/apps/{app}/appInfos", params={"include": "appInfoLocalizations,primaryCategory,ageRatingDeclaration", "limit": 5})
if st == 200 and info["data"]:
    ia = info["data"][0]
    inc2 = {(i["type"], i["id"]): i for i in info.get("included", [])}
    cat = (ia["relationships"].get("primaryCategory") or {}).get("data")
    print(f"カテゴリ：{cat['id'] if cat else 'なし'}　年齢の区分：{ia['attributes'].get('appStoreAgeRating')}　状態={ia['attributes'].get('appStoreState')}")
    need(cat, "カテゴリ")
    for (t, _), i in inc2.items():
        if t == "appInfoLocalizations":
            a = i["attributes"]
            print(f"[{a.get('locale')}] 名前={a.get('name')} サブタイトル={'あり' if a.get('subtitle') else 'なし'} プライバシーポリシーの URL={'あり' if a.get('privacyPolicyUrl') else 'なし'}")
            need(a.get("privacyPolicyUrl"), f"{a.get('locale')} のプライバシーポリシーの URL")
else:
    print(f"アプリの情報を読めない：{st} {info.get('error', '')}")

st, ps = call("GET", f"/v1/apps/{app}/appPriceSchedule", params={"include": "manualPrices,baseTerritory"})
if st == 200:
    base = (ps["data"]["relationships"].get("baseTerritory") or {}).get("data")
    n = len((ps["data"]["relationships"].get("manualPrices") or {}).get("data") or [])
    print(f"価格：基準の国={base['id'] if base else 'なし'} 手で決めた価格={n} 件")
    need(n > 0, "価格")
else:
    print(f"価格を読めない：{st} {ps.get('error', '')}")
    missing.append("価格（読めなかった）")

st, av = call("GET", f"/v1/apps/{app}/appAvailabilityV2", params={"include": "territoryAvailabilities", "limit[territoryAvailabilities]": 50})
if st == 200:
    # 国の名前は関係に入っていない。id が {"s": アプリ, "t": 国} を base64 にしたものなので、そこから読む
    def territory(i):
        try:
            return json.loads(base64.b64decode(i["id"] + "=" * (-len(i["id"]) % 4))).get("t", "?")
        except ValueError:
            return "?"
    on = [territory(i) for i in av.get("included", []) if i["type"] == "territoryAvailabilities" and i["attributes"].get("available")]
    print(f"出す国・地域：{len(on)} か所 {sorted(on)[:10]}　新しい国に自動で出す={av['data']['attributes'].get('availableInNewTerritories')}")
    need(on, "出す国・地域")
else:
    print(f"出す国・地域を読めない：{st} {av.get('error', '')}")

# 審査への提出（「審査用に追加」で下書きができ、「審査へ提出」で submitted が true になる）
st, subs = call("GET", f"/v1/apps/{app}/reviewSubmissions", params={"filter[platform]": "IOS", "limit": 5, "include": "items"})
if st == 200:
    for x in subs["data"]:
        xa = x["attributes"]
        items = [i["attributes"].get("state") for i in subs.get("included", []) if i["type"] == "reviewSubmissionItems"
                 and i["id"] in {d["id"] for d in (x["relationships"].get("items", {}).get("data") or [])}]
        print(f"審査への提出：状態={xa.get('state')} 出した日時={xa.get('submittedDate')} 中身={items}")
    if not subs["data"]:
        print("審査への提出：まだ 1 つも無い")
else:
    print(f"審査への提出を読めない：{st} {subs.get('error', '')}")

print("API で読めないもの（App Store Connect の画面で見る）：App のプライバシー（データを収集しない）、有料アプリの契約、Mac と Vision Pro での配信")
print("足りないもの：" + ("なし" if not missing else " / ".join(missing)))

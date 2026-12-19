"""審査の連絡先（名前・電話・メール）を、同じアカウントの App Store Connect にもう入っている分から写す。
探す順：このアプリの TestFlight の連絡先 → ほかのアプリの TestFlight の連絡先 → ほかのアプリの審査の連絡先。
このリポジトリは公開なので、値・ほかのアプリの名前は一切出さない（どこから写したかと、成否だけ出す）。審査には出さない。"""
import sys
from asc_api import call, app_id

KEYS = ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")


def full(a):
    return bool(a) and all(a.get(k) for k in KEYS)


def codes(body):   # エラーの文には値が入ることがあるので、種類だけ出す
    return " / ".join(part.split(":")[0] for part in str(body.get("error", "")).split(" / "))


def find(me):
    st, r = call("GET", f"/v1/apps/{me}/betaAppReviewDetail")
    if st == 200 and full((r.get("data") or {}).get("attributes")):
        return "このアプリの TestFlight の連絡先", r["data"]["attributes"]
    st, apps = call("GET", "/v1/apps", params={"limit": 200})
    others = [a["id"] for a in apps.get("data", []) if a["id"] != me] if st == 200 else []
    for a in others:
        st, r = call("GET", f"/v1/apps/{a}/betaAppReviewDetail")
        if st == 200 and full((r.get("data") or {}).get("attributes")):
            return "ほかのアプリの TestFlight の連絡先", r["data"]["attributes"]
    for a in others:
        st, vs = call("GET", f"/v1/apps/{a}/appStoreVersions", params={"limit": 5, "include": "appStoreReviewDetail"})
        for i in (vs.get("included") or []) if st == 200 else []:
            if i["type"] == "appStoreReviewDetails" and full(i["attributes"]):
                return "ほかのアプリの審査の連絡先", i["attributes"]
    return None, None


me = app_id()
st, vs = call("GET", f"/v1/apps/{me}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5})
ver = next((v for v in vs.get("data", []) if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"), None) if st == 200 else None
if not ver:
    sys.exit("提出の準備中のバージョンがない")
st, rd = call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
cur = rd.get("data") if st == 200 else None
if cur and full(cur["attributes"]):
    print("審査の連絡先：もう入っている")
    sys.exit(0)
where, src = find(me)
if not src:
    sys.exit("審査の連絡先：写せる元が見つからなかった（持ち主が入れる）")
attrs = {k: src[k] for k in KEYS}
if cur:
    st, res = call("PATCH", f"/v1/appStoreReviewDetails/{cur['id']}", {"data": {"type": "appStoreReviewDetails", "id": cur["id"], "attributes": attrs}})
else:
    st, res = call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": dict(attrs, demoAccountRequired=False),
                   "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}})
if st >= 300:
    sys.exit(f"審査の連絡先：{where}から写そうとして、できなかった（{st} {codes(res)}）")
print(f"審査の連絡先：{where}から写した")

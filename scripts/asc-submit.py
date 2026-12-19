"""提出の準備中のバージョンを審査に出す（利用者が 2026-12-19 に「君が出していい」と決めた）。
submit-request.txt に 1 行足して push すると、Actions の asc-submit が動かす。
資料：https://developer.apple.com/documentation/appstoreconnectapi/post-v1-reviewsubmissions
      https://developer.apple.com/documentation/appstoreconnectapi/post-v1-reviewsubmissionitems
      https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-reviewsubmissions-_id_"""
import sys
from asc_api import call, app_id


def must(res, what):
    status, body = res
    if status >= 300:
        sys.exit(f"できなかった：{what}（{status} {body.get('error')}）")
    return body


app = app_id()
vers = must(call("GET", f"/v1/apps/{app}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5}), "バージョンを読む")["data"]
ver = next((v for v in vers if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"), None)
if not ver:
    sys.exit("提出の準備中のバージョンがない：" + str([(v["attributes"]["versionString"], v["attributes"]["appStoreState"]) for v in vers]))
build = must(call("GET", f"/v1/appStoreVersions/{ver['id']}/build"), "選んだビルドを読む").get("data")
if not build:
    sys.exit("ビルドが選ばれていない")
print(f"出すもの：バージョン {ver['attributes']['versionString']}・ビルド {build['attributes']['version']}")
# まだ出していない提出の束があれば使う
subs = must(call("GET", "/v1/reviewSubmissions", params={"filter[app]": app, "filter[platform]": "IOS",
                                                          "filter[state]": "READY_FOR_REVIEW"}), "提出の束を読む")["data"]
if subs:
    sub = subs[0]
else:
    sub = must(call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}), "提出の束を作る")["data"]
items = must(call("GET", f"/v1/reviewSubmissions/{sub['id']}/items", params={"include": "appStoreVersion"}), "束の中身を読む")["data"]
if not any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == ver["id"] for i in items):
    must(call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}}), "バージョンを束に入れる")
done = must(call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"],
                                                                          "attributes": {"submitted": True}}}), "審査に出す")["data"]
print(f"審査に出した：状態={done['attributes'].get('state')}")

"""審査に出す（利用者が 2026-12-19 に「君が出していい」と決めた）。submit-request.txt に 1 行足して push すると、Actions の asc-submit が動かす。
いちばん下の行の先頭がビルド番号なら（例：「90 2026-12-19T18:00:00Z」）、そのビルドに差し替えてから出す。
すでに審査待ちで別のビルドが入っているときは、いったん取り下げてから差し替える（審査の順番は最初からになる）。
資料：https://developer.apple.com/documentation/appstoreconnectapi/post-v1-reviewsubmissions
      https://developer.apple.com/documentation/appstoreconnectapi/post-v1-reviewsubmissionitems
      https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-reviewsubmissions-_id_"""
import sys, time
from pathlib import Path
from asc_api import call, app_id

EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")


def must(res, what):
    status, body = res
    if status >= 300:
        sys.exit(f"できなかった：{what}（{status} {body.get('error')}）")
    return body


def versions():
    return must(call("GET", f"/v1/apps/{app}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5}), "バージョンを読む")["data"]


last = Path(__file__).resolve().parent.parent.joinpath("submit-request.txt").read_text().strip().splitlines()[-1].split()
want = last[0] if len(last) > 1 and last[0].isdigit() else None
cancel_only = len(last) > 1 and last[0] == "cancel"   # 「cancel 日時」：取り下げるだけ（文面を直してから出し直すため）
app = app_id()
ver = next((v for v in versions() if v["attributes"]["appStoreState"] in EDITABLE + ("WAITING_FOR_REVIEW",)), None)
if not ver:
    sys.exit("出せるバージョンがない：" + str([(v["attributes"]["versionString"], v["attributes"]["appStoreState"]) for v in versions()]))
vs = ver["attributes"]["versionString"]
now = (must(call("GET", f"/v1/appStoreVersions/{ver['id']}/build"), "選んだビルドを読む").get("data") or {})
have = now.get("attributes", {}).get("version")
print(f"バージョン {vs}：状態={ver['attributes']['appStoreState']}・選んであるビルド={have}・出したいビルド={want or have}")

if ver["attributes"]["appStoreState"] == "WAITING_FOR_REVIEW":
    if not cancel_only and (not want or want == have):
        sys.exit("もう審査待ち（変えるものがない）")
    subs = must(call("GET", "/v1/reviewSubmissions", params={"filter[app]": app, "filter[platform]": "IOS",
                                                              "filter[state]": "WAITING_FOR_REVIEW"}), "審査待ちの束を読む")["data"]
    for s in subs:
        must(call("PATCH", f"/v1/reviewSubmissions/{s['id']}", {"data": {"type": "reviewSubmissions", "id": s["id"],
                                                                         "attributes": {"canceled": True}}}), "審査を取り下げる")
        print("審査を取り下げた")
    for _ in range(30):
        time.sleep(10)
        ver = next(v for v in versions() if v["id"] == ver["id"])
        if ver["attributes"]["appStoreState"] in EDITABLE:
            break
    print(f"取り下げたあとの状態：{ver['attributes']['appStoreState']}")
    if ver["attributes"]["appStoreState"] not in EDITABLE:
        sys.exit("取り下げが終わらない（あとでもう一度）")

if cancel_only:
    sys.exit(0)

if want and want != have:
    builds = must(call("GET", "/v1/builds", params={"filter[app]": app, "filter[version]": want, "filter[preReleaseVersion.version]": vs}), "ビルドを読む")["data"]
    if len(builds) != 1 or builds[0]["attributes"]["processingState"] != "VALID" or builds[0]["attributes"]["expired"]:
        sys.exit(f"ビルド {want} を選べない（{[(b['attributes']['processingState'], b['attributes']['expired']) for b in builds]}）")
    must(call("PATCH", f"/v1/appStoreVersions/{ver['id']}/relationships/build", {"data": {"type": "builds", "id": builds[0]["id"]}}), "ビルドを選ぶ")
    print(f"ビルド {want} を選んだ")

# まだ出していない束があれば使う（取り下げた束は使えないので、新しく作る）
subs = must(call("GET", "/v1/reviewSubmissions", params={"filter[app]": app, "filter[platform]": "IOS",
                                                          "filter[state]": "READY_FOR_REVIEW"}), "提出の束を読む")["data"]
sub = subs[0] if subs else must(call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
    "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}), "提出の束を作る")["data"]
items = must(call("GET", f"/v1/reviewSubmissions/{sub['id']}/items", params={"include": "appStoreVersion"}), "束の中身を読む")["data"]
if not any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == ver["id"] for i in items):
    must(call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}}), "バージョンを束に入れる")
done = must(call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"],
                                                                          "attributes": {"submitted": True}}}), "審査に出す")["data"]
final = must(call("GET", f"/v1/appStoreVersions/{ver['id']}/build"), "選んだビルドを読み直す")["data"]
print(f"審査に出した：状態={done['attributes'].get('state')}・ビルド {final['attributes']['version']}")

"""提出の準備中のバージョンに、出すビルドを選ぶ（App Store Connect の画面の「ビルド」の欄と同じ）。
ビルド番号は build-request.txt のいちばん下の行の先頭（例：「82 2026-12-18T02:10:00Z」）。審査には出さない。"""
import sys
from pathlib import Path
from asc_api import call, app_id


def must(res, what):
    status, body = res
    if status >= 300:
        sys.exit(f"できなかった：{what}（{status} {body.get('error')}）")
    return body


number = Path(__file__).resolve().parent.parent.joinpath("build-request.txt").read_text().strip().splitlines()[-1].split()[0]
app = app_id()
versions = must(call("GET", f"/v1/apps/{app}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5}), "バージョンを読む")["data"]
ver = next((v for v in versions if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"), None)
if not ver:
    sys.exit("提出の準備中のバージョンがない")
builds = must(call("GET", "/v1/builds", params={"filter[app]": app, "filter[version]": number, "filter[preReleaseVersion.version]": ver["attributes"]["versionString"]}), "ビルドを読む")["data"]
if len(builds) != 1:
    sys.exit(f"バージョン {ver['attributes']['versionString']} のビルド {number} が {len(builds)} 個見つかった（1 個のはず）")
b = builds[0]
if b["attributes"]["processingState"] != "VALID" or b["attributes"]["expired"]:
    sys.exit(f"ビルド {number} は選べない状態（処理 {b['attributes']['processingState']}・期限切れ {b['attributes']['expired']}）")
must(call("PATCH", f"/v1/appStoreVersions/{ver['id']}/relationships/build", {"data": {"type": "builds", "id": b["id"]}}), "ビルドを選ぶ")
now = must(call("GET", f"/v1/appStoreVersions/{ver['id']}/build"), "選んだビルドを読み直す")["data"]
print(f"バージョン {ver['attributes']['versionString']} に選ばれているビルド：{now['attributes']['version'] if now else 'なし'}")

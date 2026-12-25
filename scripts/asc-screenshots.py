"""store/screenshots/<言語>/*.png を App Store Connect に入れる（6.9 インチ iPhone の枠。いま入っている分は入れ替える）。
鍵は環境変数から読む。画像の名前の順に並ぶ。"""
import hashlib, sys, urllib.request
from pathlib import Path
from asc_api import call, app_id

ROOT = Path(__file__).resolve().parent.parent / "store" / "screenshots"
TYPE = "APP_IPHONE_67"   # 1290×2796


def must(res, what):
    status, body = res
    if status >= 300:
        sys.exit(f"できなかった：{what}（{status} {body.get('error')}）")
    return body


def main():
    versions = must(call("GET", f"/v1/apps/{app_id()}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5}), "バージョンを読む")["data"]
    ver = next((v for v in versions if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"), None)
    if not ver:
        sys.exit("提出の準備中のバージョンがない")
    locs = must(call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations"), "言語を読む")["data"]
    for loc in locs:
        lang = loc["attributes"]["locale"]
        files = sorted((ROOT / lang).glob("*.png")) if (ROOT / lang).is_dir() else []
        if not files:
            print(f"{lang}：画像がないので飛ばした")
            continue
        sets = must(call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets"), "枠を読む")["data"]
        sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == TYPE), None)
        if sset:
            old = must(call("GET", f"/v1/appScreenshotSets/{sset['id']}/appScreenshots"), "いまの画像を読む")["data"]
            for o in old:
                must(call("DELETE", f"/v1/appScreenshots/{o['id']}"), "いまの画像を消す")
        else:
            sset = must(call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": TYPE},
                        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}), "枠を作る")["data"]
        for f in files:
            data = f.read_bytes()
            shot = must(call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(data)},
                        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sset["id"]}}}}}), f"{f.name} の場所を取る")["data"]
            for op in shot["attributes"]["uploadOperations"]:
                req = urllib.request.Request(op["url"], method=op["method"], data=data[op["offset"]:op["offset"] + op["length"]],
                                             headers={h["name"]: h["value"] for h in op["requestHeaders"]})
                with urllib.request.urlopen(req, timeout=120):
                    pass
            must(call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}), f"{f.name} を確定する")
            print(f"{lang}：{f.name} を入れた")


main()

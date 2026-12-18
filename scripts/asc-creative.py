"""store/creative/<言語>/header.png・search.png を App Store Connect の「ヘッダー」と「検索結果」に入れる（iOS 27 からの creative assets）。
アセットライブラリに画像を上げ、提出の準備中のバージョンの各言語に置く。いま置いてある分は入れ替える。鍵は環境変数から読む。
作りの出典：https://developer.apple.com/documentation/appstoreconnectapi/app-asset-library
枠の名前（placementGroup）は決め打ちにせず、Apple の一覧（appAssetLibraryRefData）から読む。"""
import json, sys, time, urllib.request
from pathlib import Path
from asc_api import call, app_id

ROOT = Path(__file__).resolve().parent.parent / "store" / "creative"
KINDS = {"header.png": "PRODUCT_PAGE_HEADER_ASSET", "search.png": "APP_STORE_SEARCH_RESULTS_ASSET"}


def must(res, what):
    status, body = res
    if status >= 300:
        sys.exit(f"できなかった：{what}（{status} {body.get('error')}）")
    return body


def groups_for(ref, ptype, spec):
    """この置き場所（ptype）で、この画像の仕様（spec）を受け付ける枠の名前を返す。"""
    entry = next((e for e in ref.get("placementTypes", []) if ptype in [v for v in e.values() if isinstance(v, str)]), None)
    if not entry:
        sys.exit(f"Apple の一覧に {ptype} がない（このアプリではまだ使えない）")
    out = []
    for m in entry.get("specMappings", []):
        names = [v for v in m.values() if isinstance(v, str)]
        specs = next((v for v in m.values() if isinstance(v, list)), [])
        if spec in specs and names:
            out.append(names[0])
    if not out:
        sys.exit(f"{ptype}：この画像の仕様を受け付ける枠がない\n{json.dumps(entry, ensure_ascii=False)[:1500]}")
    return out


def upload(lib, f, lang):
    data = f.read_bytes()
    img = must(call("POST", "/v1/appAssetLibraryImages", {"data": {"type": "appAssetLibraryImages",
               "attributes": {"fileName": f"{lang}-{f.name}", "fileSize": len(data), "category": "CREATIVE_ASSETS", "referenceName": f"Sotto {f.stem} {lang}"},
               "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": lib}}}}}), f"{lang} {f.name} の場所を取る")["data"]
    for op in img["attributes"]["uploadOperations"]:
        req = urllib.request.Request(op["url"], method=op["method"], data=data[op["offset"]:op["offset"] + op["length"]],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        with urllib.request.urlopen(req, timeout=180):
            pass
    must(call("PATCH", f"/v1/appAssetLibraryImages/{img['id']}", {"data": {"type": "appAssetLibraryImages", "id": img["id"], "attributes": {"uploaded": True}}}), f"{lang} {f.name} を確定する")
    for _ in range(40):
        a = must(call("GET", f"/v1/appAssetLibraryImages/{img['id']}"), "画像の状態を読む")["data"]["attributes"]
        if a["state"] == "PREPARE_FOR_SUBMISSION":
            return img["id"], a["specId"]
        if a["state"] == "FAILED":
            sys.exit(f"{lang} {f.name}：Apple の処理で失敗（{a.get('stateDetails')}）")
        time.sleep(6)
    sys.exit(f"{lang} {f.name}：4 分待っても処理が終わらない（状態 {a['state']}）")


def main():
    versions = must(call("GET", f"/v1/apps/{app_id()}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 5}), "バージョンを読む")["data"]
    ver = next((v for v in versions if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"), None)
    if not ver:
        sys.exit("提出の準備中のバージョンがない")
    lib = must(call("GET", f"/v1/apps/{app_id()}/assetLibrary"), "アセットライブラリを読む")["data"]["id"]
    # 前の実行が途中で止まって、上げかけのまま残った画像を片づける
    for o in must(call("GET", f"/v1/appAssetLibraries/{lib}/images", params={"filter[state]": "AWAITING_UPLOAD", "limit": 50}), "上げかけの画像を読む")["data"]:
        if (o["attributes"].get("referenceName") or "").startswith("Sotto "):
            must(call("DELETE", f"/v1/appAssetLibraryImages/{o['id']}"), "上げかけの画像を消す")
            print(f"上げかけの {o['attributes']['referenceName']} を消した")
    ref = must(call("GET", "/v1/appAssetLibraryRefData", params={"fields[appAssetLibraryRefData]": "placementTypes", "filter[placementTypes]": ",".join(KINDS.values())}),
               "Apple の一覧を読む")["data"]
    ref = (ref[0] if isinstance(ref, list) else ref)["attributes"]
    locs = must(call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations"), "言語を読む")["data"]
    for loc in locs:
        lang = loc["attributes"]["locale"]
        for name, ptype in KINDS.items():
            f = ROOT / lang / name
            if not f.is_file():
                print(f"{lang}：{name} がないので飛ばした")
                continue
            image, spec = upload(lib, f, lang)
            old = must(call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/placements", params={"filter[placementType]": ptype, "include": "image"}), "いまの置き場所を読む")
            for o in old["data"]:
                must(call("DELETE", f"/v1/appAssetLibraryPlacements/{o['id']}"), "いまの置き場所を外す")
                old_image = ((o.get("relationships", {}).get("image") or {}).get("data") or {}).get("id")
                if old_image:
                    status, body = call("DELETE", f"/v1/appAssetLibraryImages/{old_image}")
                    print(f"{lang}：前の画像を{'消した' if status < 300 else '残した（' + str(body.get('error')) + '）'}")
            group = groups_for(ref, ptype, spec)
            p = must(call("POST", "/v1/appAssetLibraryPlacements", {"data": {"type": "appAssetLibraryPlacements",
                     "attributes": {"placementType": ptype, "placementGroup": group[0]},
                     "relationships": {"image": {"data": {"type": "appAssetLibraryImages", "id": image}},
                                       "appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}), f"{lang} {name} を置く")["data"]
            print(f"{lang}：{name} を入れた（{ptype}・枠 {group[0]}・状態 {p['attributes']['state']}）")


main()

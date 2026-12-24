"""store/creative/<言語>/header.png・search.png を App Store Connect の「ヘッダー」と「検索結果」に入れる（iOS 27 からの creative assets）。
アセットライブラリに画像を上げ、提出の準備中のバージョンの各言語に置く。いま置いてある分は入れ替える。鍵は環境変数から読む。
公開中のバージョンの置き場所と、承認された画像には触らない（承認された画像は Apple も消させない。前の分は、次のバージョンが出ると自動でしまわれる）。
  https://developer.apple.com/help/app-store-connect/manage-app-information/manage-your-app-store-assets
作りの出典：https://developer.apple.com/documentation/appstoreconnectapi/app-asset-library
枠の名前（placementGroup）は決め打ちにせず、Apple の一覧（appAssetLibraryRefData）から読む。"""
import hashlib, json, sys, time, urllib.request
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


def image_name(f, lang):
    """画像の名前。中身が違えば名前も違うので、公開中の画像とぶつからない。"""
    return f"Sotto {f.stem} {lang} {hashlib.sha256(f.read_bytes()).hexdigest()[:8]}"


def upload(lib, f, lang):
    data = f.read_bytes()
    img = must(call("POST", "/v1/appAssetLibraryImages", {"data": {"type": "appAssetLibraryImages",
               "attributes": {"fileName": f"{lang}-{f.name}", "fileSize": len(data), "category": "CREATIVE_ASSETS", "referenceName": image_name(f, lang)},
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
            # 新しい画像を先に上げ、そろってから 1 つずつ置き換える（途中で止まっても、いまの分が残る）
            same = must(call("GET", f"/v1/appAssetLibraries/{lib}/images", params={"filter[referenceName]": image_name(f, lang), "limit": 5}), "同じ画像を探す")["data"]
            ready = next((o for o in same if o["attributes"]["state"] in ("PREPARE_FOR_SUBMISSION", "APPROVED")), None)
            if ready:
                image, spec = ready["id"], ready["attributes"]["specId"]
                print(f"{lang}：同じ {name} がもうライブラリにあるので、それを使う（状態 {ready['attributes']['state']}）")
            else:
                image, spec = upload(lib, f, lang)
            group = groups_for(ref, ptype, spec)
            # 1 つの枠に 1 枚しか置けないので、このバージョンの置き場所だけを先に空ける
            old = must(call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/placements", params={"filter[placementType]": ptype}), "いまの置き場所を読む")
            for o in old["data"]:
                must(call("DELETE", f"/v1/appAssetLibraryPlacements/{o['id']}"), "いまの置き場所を外す")
            p = must(call("POST", "/v1/appAssetLibraryPlacements", {"data": {"type": "appAssetLibraryPlacements",
                     "attributes": {"placementType": ptype, "placementGroup": group[0]},
                     "relationships": {"image": {"data": {"type": "appAssetLibraryImages", "id": image}},
                                       "appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}), f"{lang} {name} を置く")["data"]
            print(f"{lang}：{name} を入れた（{ptype}・枠 {group[0]}・状態 {p['attributes']['state']}）")
        now = must(call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/placements", params={"limit": 50}), "置いたものを読み直す")["data"]
        kinds = [p["attributes"]["placementType"] for p in now]
        count = {k: kinds.count(k) for k in sorted(set(kinds))}
        print(f"{ver['attributes']['versionString']} {lang}：いま置いてある画像 {count}")


main()

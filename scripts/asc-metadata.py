#!/usr/bin/env python3
"""App Store に載せる文面・カテゴリ・年齢の申告・審査へのメモを store/metadata.json から入れる。
metadata-request.txt に 1 行足して push すると、Actions の asc-metadata が動かす。鍵と個人の情報は出さない。
審査の連絡先（名前・電話・メール）は個人の情報なので、ここでは入れない（持ち主が入れる）。
資料：
  https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-appstoreversionlocalizations-_id_
  https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-appinfos-_id_
  https://developer.apple.com/documentation/appstoreconnectapi/patch-v1-ageratingdeclarations-_id_
  https://developer.apple.com/documentation/appstoreconnectapi/post-v1-appstorereviewdetails
"""
import json, re
from pathlib import Path
from asc_api import call, app_id

meta = json.load(open("store/metadata.json", encoding="utf-8"))
ok = True


def report(label, st, res):
    global ok
    good = st in (200, 201)
    ok &= good
    print(f"{label} → {'できた' if good else '失敗 ' + str(st) + ' ' + res.get('error', '')[:400]}")


aid = app_id()
EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")

# 次のバージョン：project.yml の MARKETING_VERSION が App Store Connect にまだ無ければ作る（公開のしかたは前と同じ「通ったら自動」）。
# 先に作るのは、作ると App 情報（カテゴリ・サブタイトル）にも書き直せる控えができるため。
# https://developer.apple.com/documentation/appstoreconnectapi/post-v1-appstoreversions
want = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', Path("project.yml").read_text()).group(1)
st, r = call("GET", f"/v1/apps/{aid}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 10})
all_vers = r.get("data", [])
print("いまあるバージョン：" + str([(v["attributes"].get("versionString"), v["attributes"].get("appStoreState")) for v in all_vers]))
if st == 200 and not any(v["attributes"].get("versionString") == want for v in all_vers) \
        and not any(v["attributes"].get("appStoreState") in EDITABLE for v in all_vers):
    st, res = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": want, "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})
    report(f"バージョン {want} を作る", st, res)

# 権利の申告（ほかの人の作品を使っていない）
st, res = call("PATCH", f"/v1/apps/{aid}", {"data": {"type": "apps", "id": aid,
                                                       "attributes": {"contentRightsDeclaration": meta["contentRights"]}}})
report("権利の申告", st, res)

# カテゴリとサブタイトル（App 情報）
st, r = call("GET", f"/v1/apps/{aid}/appInfos", params={"include": "appInfoLocalizations,ageRatingDeclaration"})
infos = [i for i in r["data"] if i["attributes"].get("state") not in ("READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO")]
if not infos:
    raise SystemExit("書き直せる App 情報が無い：" + str([i["attributes"].get("state") for i in r["data"]]))
info = infos[0]
st, res = call("PATCH", f"/v1/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
    "primaryCategory": {"data": {"type": "appCategories", "id": meta["category"]}}}}})
report(f"カテゴリ {meta['category']}", st, res)
mine = {x["id"] for x in info["relationships"]["appInfoLocalizations"]["data"]}
for loc_obj in [i for i in r.get("included", []) if i["type"] == "appInfoLocalizations" and i["id"] in mine]:
    loc = loc_obj["attributes"]["locale"]
    if loc in meta["localizations"]:
        st, res = call("PATCH", f"/v1/appInfoLocalizations/{loc_obj['id']}", {"data": {
            "type": "appInfoLocalizations", "id": loc_obj["id"],
            "attributes": {"subtitle": meta["localizations"][loc]["subtitle"]}}})
        report(f"サブタイトル {loc}", st, res)

# 年齢の申告：暴力・性的な内容・ギャンブル・通信などは無い
st, ar = call("GET", f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
if st == 200:
    decl = ar["data"]
    strings = ["alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
               "medicalOrTreatmentInformation", "profanityOrCrudeHumor", "sexualContentGraphicAndNudity",
               "sexualContentOrNudity", "horrorOrFearThemes", "matureOrSuggestiveThemes", "violenceCartoonOrFantasy",
               "violenceRealisticProlongedGraphicOrSadistic", "violenceRealistic"]
    bools = ["advertising", "gambling", "healthOrWellnessTopics", "lootBox", "messagingAndChat", "parentalControls",
             "ageAssurance", "socialMedia", "socialMediaAgeRestricted", "sharedLocation", "datingAndRelationships",
             "unrestrictedWebAccess", "userGeneratedContent"]
    attrs = {k: "NONE" for k in strings} | {k: False for k in bools}
    st, res = call("PATCH", f"/v1/ageRatingDeclarations/{decl['id']}",
                   {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": attrs}})
    report("年齢の申告（どれも該当なし）", st, res)
else:
    ok = False
    print(f"年齢の申告を読めない：{st} {ar.get('error', '')}")

# 文面（提出前のバージョン）
st, r = call("GET", f"/v1/apps/{aid}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 10})
vers = [v for v in r.get("data", []) if v["attributes"].get("appStoreState") in EDITABLE]
# 「このバージョンの新機能」は 2 つ目のバージョンからだけ送れる（最初のバージョンでは Apple が断る）
first = len(r.get("data", [])) <= 1
if not vers:
    ok = False
    print("文面を入れられるバージョンが無い：" + str([(v["attributes"].get("versionString"), v["attributes"].get("appStoreState"))
                                                for v in r.get("data", [])]))
else:
    ver = vers[0]
    print(f"バージョン：{ver['attributes'].get('versionString')} 状態={ver['attributes'].get('appStoreState')}")
    st, res = call("PATCH", f"/v1/appStoreVersions/{ver['id']}", {"data": {"type": "appStoreVersions", "id": ver["id"],
                                                                         "attributes": {"copyright": meta["copyright"]}}})
    report(f"著作権の表記「{meta['copyright']}」", st, res)
    st, lr = call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations")
    have = {l["attributes"]["locale"]: l["id"] for l in lr.get("data", [])}
    for loc, v in meta["localizations"].items():
        attrs = {k: v[k] for k in ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")}
        if not first and v.get("whatsNew"):
            attrs["whatsNew"] = v["whatsNew"]
        if loc in have:
            st, res = call("PATCH", f"/v1/appStoreVersionLocalizations/{have[loc]}", {"data": {
                "type": "appStoreVersionLocalizations", "id": have[loc], "attributes": attrs}})
        else:
            st, res = call("POST", "/v1/appStoreVersionLocalizations", {"data": {
                "type": "appStoreVersionLocalizations", "attributes": {"locale": loc, **attrs},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}})
        report(f"文面 {loc}", st, res)

    # 審査へのメモ（連絡先は入れない）
    st, rd = call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
    attrs = {"notes": meta["reviewNotes"], "demoAccountRequired": False}
    if st == 200 and rd.get("data") and rd["data"]["attributes"].get("notes") == meta["reviewNotes"]:
        st, res = 200, {}
        print("審査へのメモ：もう同じものが入っている（連絡先が空のあいだは書き直せないので、そのままにする）")
        filled = all(rd["data"]["attributes"].get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail"))
    elif st == 200 and rd.get("data"):
        st, res = call("PATCH", f"/v1/appStoreReviewDetails/{rd['data']['id']}", {"data": {
            "type": "appStoreReviewDetails", "id": rd["data"]["id"], "attributes": attrs}})
        filled = all(rd["data"]["attributes"].get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail"))
    else:
        st, res = call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}})
        filled = False
    report("審査へのメモ", st, res)
    print(f"審査の連絡先：{'入っている' if filled else 'まだ（持ち主が入れる）'}")

print("まとめ：" + ("全部できた" if ok else "できなかったものがある（上を見る）"))

#!/usr/bin/env python3
"""TestFlight で送られた「落ちた」報告（beta feedback crash submissions）から、落ちた場所だけを出す。

リポは公開なので、ログには個人に結びつく行（テスターの名前・メール・コメント、端末の識別子）を出さない。
出すのは：ビルド番号、送られた日時、例外の種類・理由、落ちたスレッドの呼び出し（アプリの行を中心に）。
資料：https://developer.apple.com/documentation/appstoreconnectapi/get-v1-apps-_id_-betafeedbackcrashsubmissions
      https://developer.apple.com/documentation/appstoreconnectapi/get-v1-betafeedbackcrashsubmissions-_id_-crashlog
"""
import base64, json, os, re, sys, time, urllib.parse, urllib.request

import jwt

BUNDLE = "com.seventhwell.ShizukaCamera"
API = "https://api.appstoreconnect.apple.com"


def key_pem():
    raw = os.environ["ASC_KEY_P8_BASE64"].strip()
    if "BEGIN PRIVATE KEY" in raw:
        return raw
    return base64.b64decode(raw).decode()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                      key_pem(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"})


def get(path, params=None):
    url = API + path + ("?" + urllib.parse.urlencode(params) if params else "")
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token()})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def pick(text):
    """クラッシュログ（.ips の JSON か、古い文字の形）から、落ちた場所の行だけを返す"""
    out = []
    try:
        # .ips は 1 行目が見出しの JSON、2 行目以降が本体の JSON
        head, body = text.split("\n", 1)
        j = json.loads(body)
        h = json.loads(head)
        out.append(f"アプリのバージョン: {h.get('app_version')} ({h.get('build_version')})  OS: {h.get('os_version')}")
        exc = j.get("exception", {})
        out.append(f"例外: {exc.get('type')} {exc.get('signal', '')} {exc.get('subtype', '')}")
        term = j.get("termination", {})
        if term:
            out.append(f"終わり方: {term.get('namespace')} {term.get('code')} {term.get('indicator', '')}")
        for k in ("asi", "lastExceptionBacktrace"):
            if k in j and k == "asi":
                out.append("メッセージ: " + json.dumps(j[k], ensure_ascii=False)[:1500])
        images = j.get("usedImages", [])
        def frames(fr):
            res = []
            for f in fr[:40]:
                img = images[f["imageIndex"]]["name"] if f.get("imageIndex") is not None and f["imageIndex"] < len(images) else "?"
                sym = f.get("symbol", "")
                loc = f" {f.get('sourceFile')}:{f.get('sourceLine')}" if f.get("sourceFile") else ""
                res.append(f"  {img}  {sym}{loc}  +{f.get('imageOffset')}")
            return res
        if j.get("lastExceptionBacktrace"):
            out.append("例外を投げた呼び出し:")
            out += frames(j["lastExceptionBacktrace"])
        for t in j.get("threads", []):
            if t.get("triggered"):
                out.append("落ちたスレッド:")
                out += frames(t.get("frames", []))
        return "\n".join(out)
    except Exception:
        pass
    # 文字の形：見出しの数行と、落ちたスレッドの部分だけ
    keep = []
    lines = text.splitlines()
    for ln in lines:
        if re.match(r"^(Version|OS Version|Exception Type|Exception Codes|Exception Reason|Termination Reason|Triggered by Thread|Crashed Thread)", ln):
            keep.append(ln)
    m = None
    for i, ln in enumerate(lines):
        if re.match(r"^Thread \d+( name: .*)? ?Crashed", ln) or re.match(r"^Last Exception Backtrace", ln):
            keep.append(ln)
            for nxt in lines[i + 1:i + 40]:
                if not nxt.strip() or nxt.startswith("Thread "):
                    break
                keep.append(nxt)
    return "\n".join(keep) or "(落ちた場所の行を見つけられなかった)"


def main():
    apps = get("/v1/apps", {"filter[bundleId]": BUNDLE})["data"]
    if not apps:
        sys.exit("アプリが見つからない")
    app = apps[0]["id"]
    subs = get(f"/v1/apps/{app}/betaFeedbackCrashSubmissions", {"limit": 10, "sort": "-createdDate", "include": "build"})
    builds = {b["id"]: b["attributes"].get("version") for b in subs.get("included", []) if b["type"] == "builds"}
    data = subs.get("data", [])
    print(f"送られた報告: {len(data)} 件（新しい順、最大 10 件）")
    for s in data:
        a = s["attributes"]
        bid = (s.get("relationships", {}).get("build", {}).get("data") or {}).get("id")
        print("=" * 70)
        print(f"日時: {a.get('createdDate')}  ビルド: {builds.get(bid, '?')}  機種: {a.get('deviceModel')}  OS: {a.get('osVersion')}")
        try:
            log = get(f"/v1/betaFeedbackCrashSubmissions/{s['id']}/crashLog")
            print(pick(log["data"]["attributes"].get("logText") or ""))
        except Exception as e:
            print(f"(クラッシュログを読めなかった: {e})")


main()

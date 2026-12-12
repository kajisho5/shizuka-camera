#!/usr/bin/env python3
"""site/public の LP・ヘルプ・サポート・プライバシー（日本語と英語）を作る。
使い方：python3 site/src/build.py（site/public に書き出す。icon.png・404.html・site.css はそのまま。
LP の動く板の JS は site/src/lp.js を site/public/lp.js に写す）。"""
from pathlib import Path
from html import escape
import hashlib, shutil

SRC = Path(__file__).resolve().parent
OUT = SRC.parent / "public"
BASE = "https://sotto.seventh-well.com"

def ver(name):
    """キャッシュを確実に切り替えるための短い印（中身のハッシュ）"""
    return hashlib.sha1((OUT / name).read_bytes()).hexdigest()[:8]

T = {
 "ja": dict(
  lang="ja", root="/", other="/en/", other_label="English",
  auto="おまかせ", pro="Pro", help="ヘルプ", support="サポート", privacy="プライバシー",
  soon="App Store で近日公開", iphone="iPhone 用・iOS 27 以降",
  foot="© SEVENTHWELL",
 ),
 "en": dict(
  lang="en", root="/en/", other="/", other_label="日本語",
  auto="Auto", pro="Pro", help="Help", support="Support", privacy="Privacy",
  soon="Coming soon to the App Store", iphone="For iPhone · iOS 27 or later",
  foot="© SEVENTHWELL",
 ),
}

def head(t, title, desc, path, theme):
    url = BASE + path
    alt_ja = BASE + (path[3:] if path.startswith("/en/") else path)
    alt_en = BASE + ("/en" + path if not path.startswith("/en/") else path)
    return f"""<!DOCTYPE html>
<html lang="{t['lang']}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escape(title)}</title>
<meta name="description" content="{escape(desc)}">
<meta property="og:title" content="{escape(title)}">
<meta property="og:description" content="{escape(desc)}">
<meta property="og:url" content="{url}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Sotto">
<meta property="og:image" content="{BASE}/icon.png">
<meta name="twitter:card" content="summary">
<link rel="canonical" href="{url}">
<link rel="alternate" hreflang="ja" href="{alt_ja}">
<link rel="alternate" hreflang="en" href="{alt_en}">
<link rel="alternate" hreflang="x-default" href="{alt_ja}">
<link rel="icon" href="/icon.png">
<link rel="apple-touch-icon" href="/icon.png">
<link rel="stylesheet" href="/site.css?v={ver('site.css')}">
</head>
<body class="{theme}">
"""

def topbar(t, current, lang_path):
    r = t["root"]
    def a(href, label, key):
        cur = ' aria-current="page"' if key == current else ""
        return f'<a href="{href}"{cur}>{label}</a>'
    mode = ""
    if current in ("auto", "pro"):
        mode = f"""<div class="mode" role="group" aria-label="{'モード' if t['lang']=='ja' else 'Mode'}">{a(r, t['auto'], 'auto')}{a(r+'pro', t['pro'], 'pro')}</div>"""
    return f"""<header class="bar">
  <a class="brand" href="{r}"><img src="/icon.png" alt="" width="32" height="32"><span>Sotto</span></a>
  {mode}
  <nav>{a(r+'help', t['help'], 'help')}{a(lang_path, t['other_label'], '_')}</nav>
</header>
"""

def footer(t):
    r = t["root"]
    return f"""<footer class="foot">
  <nav><a href="{r}">{t['auto']}</a><a href="{r}pro">{t['pro']}</a><a href="{r}help">{t['help']}</a><a href="{r}support">{t['support']}</a><a href="{r}privacy">{t['privacy']}</a></nav>
  <p>{t['foot']}</p>
</footer>
</body>
</html>
"""

def other_lang(path):
    return path[3:] or "/" if path.startswith("/en/") else "/en" + path

def page(lang, path, title, desc, theme, current, body):
    t = T[lang]
    html = head(t, title, desc, path, theme) + topbar(t, current, other_lang(path)) + body + footer(t)
    rel = path.strip("/")
    f = OUT / (rel + ".html" if rel and not rel.endswith("/") else (rel + "/index.html" if rel else "index.html"))
    if path.endswith("/") and rel:
        f = OUT / rel / "index.html"
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(html)
    print("wrote", f.relative_to(OUT))

# ---------------- おまかせ（Auto）LP ----------------
AUTO = {
 "ja": dict(
  title="Sotto — 音を立てずに撮れる iPhone のカメラ",
  desc="シャッターの音を鳴らさずに、写真とビデオを撮れる iPhone のカメラ。データはどこにも送りません。",
  kicker="SILENT CAMERA FOR iPHONE",
  h1="寝顔を、<br>起こさずに。",
  lead="Sotto は、シャッターの音を鳴らさずに写真とビデオを撮れるカメラです。開けばすぐ撮れて、撮ったものは写真アプリに入ります。",
  scenes_h="こんなときに",
  scenes=[("赤ちゃんやペットの寝顔","写真・連写・ベストショット"),("発表会・式典","4K ビデオ・録画中の写真"),("図書館・会議の資料","書類モード・PDF"),("カフェのごはん","写り・年代の写り"),("夜景・星空","重ね撮り")],
  feat_h="できること",
  feats=[("音を鳴らさない","写真もビデオも、シャッターの音を鳴らさずに撮れます。"),
         ("開いてすぐ","おまかせのまま押すだけ。明るさもピントも自動です。"),
         ("写りを選べる","ふんわり肌色、澄んだ青空、昔のレンズ風など。60年代風からガラケー風までの年代の写りも。"),
         ("書類もきれいに","紙の四隅を見つけてまっすぐに。PDF にして共有できます。"),
         ("夜も明るく","何枚も重ねて、ざらつきを減らします。三脚に置けば星空も。"),
         ("どこにも送らない","アカウントも通信もありません。撮ったものは iPhone の中にだけ残ります。")],
  pro_h="もっと自分で決めたいときは",
  pro_p="画面左上の「プロ」に切り替えると、シャッター速度・ISO・フォーカス・ホワイトバランスを自分で決められます。",
  pro_a="Pro を見る",
  ink_label="シャッターの「カシャ」という大きな音の波形が、しずかに平らな線になり、レンズの輪と Sotto の文字に集まる動き",
  steps=["カシャ", "しーん", "Sotto"], pause="動きを止める",
  lut_note="プロのときは、内蔵の 20 種類の LUT を当てて見ながら撮れます。ファイルアプリから .cube も読み込めます。",
 ),
 "en": dict(
  title="Sotto — The silent camera for iPhone",
  desc="Take photos and videos on iPhone without the shutter sound. Nothing leaves your device.",
  kicker="SILENT CAMERA FOR iPHONE",
  h1="Capture the moment.<br>Keep the quiet.",
  lead="Sotto takes photos and videos without the shutter sound. Open it and shoot — your shots go straight into Photos. (The app's screens are in Japanese.)",
  scenes_h="Made for",
  scenes=[("A sleeping baby or pet","Photo · Burst · Best shot"),("Recitals and ceremonies","4K video · Stills while recording"),("Libraries and meetings","Document mode · PDF"),("Food at a quiet café","Looks · Era looks"),("Night scenes and stars","Night stacking")],
  feat_h="What it does",
  feats=[("No shutter sound","Photos and videos, without the click."),
         ("Open and shoot","In Auto, just press the shutter. Exposure and focus are automatic."),
         ("Choose a look","Soft skin tones, clear blue skies, vintage lenses — plus era looks from the '60s to early flip phones."),
         ("Clean documents","Finds the edges of the page and straightens it. Share as PDF."),
         ("Brighter at night","Stacks several frames to cut noise. Put it on a tripod for the stars."),
         ("Stays on your iPhone","No account, no network. Your shots stay on your iPhone.")],
  pro_h="Want full control?",
  pro_p="Switch to Pro (プロ) at the top left to set shutter speed, ISO, focus and white balance yourself.",
  pro_a="See Pro",
  ink_label="The loud waveform of a shutter click settles into a quiet flat line, then gathers into a lens ring and the word Sotto",
  steps=["CLICK", "HUSH", "Sotto"], pause="Pause animation",
  lut_note="In Pro, you can shoot while monitoring through any of the 20 built-in LUTs. You can also import .cube files from the Files app.",
 ),
}

LUTUI = {
 "ja": dict(cap="LUT の見本。左が元の画、右が LUT を当てた画", label="窓の光が差す机の静物（桃・カップ・レモン・布・花瓶）。左が元の画、右が選んだ LUT を当てた画",
            orig="元の画", split="比べる位置", chips="内蔵の LUT（20 種類）", strength="強さ"),
 "en": dict(cap="LUT sample. Left: original. Right: with the LUT applied", label="A still life on a table in window light (peach, cup, lemon, cloth, vase). Left: original. Right: with the selected LUT applied",
            orig="Original", split="Compare position", chips="Built-in LUTs (20)", strength="Strength"),
}

def lut_plate(lang, key, note=None):
    u = LUTUI[lang]
    n = f'\n    <p class="lutnote">{note}</p>' if note else ""
    return f"""  <figure class="lutplate plate" data-default="tealOrange" aria-labelledby="lut-cap">
    <figcaption id="lut-cap" class="sr">{u['cap']}</figcaption>
    <div class="stage">
      <canvas role="img" aria-label="{u['label']}"></canvas>
      <span class="tag l">{u['orig']}</span><span class="tag r"></span>
      <div class="handle" role="slider" tabindex="0" aria-label="{u['split']}" aria-valuemin="0" aria-valuemax="100" aria-valuenow="50"></div>
      <p class="msg" role="status" hidden></p>
    </div>
    <div class="chips" role="radiogroup" aria-label="{u['chips']}"></div>
    <div class="lutfoot">
      <p class="lutdetail" id="lut-detail-{key}" aria-live="polite"></p>
      <label>{u['strength']} <input class="strength" type="range" min="0" max="100" value="100"><span class="strength-v">100%</span></label>
    </div>{n}
  </figure>"""

def auto_page(lang):
    c = AUTO[lang]; t = T[lang]
    scenes = "".join(f"<li><span>{a}</span><small>{b}</small></li>" for a, b in c["scenes"])
    feats = "".join(f"<div><h3>{a}</h3><p>{b}</p></div>" for a, b in c["feats"])
    body = f"""<main class="lp">
<section class="hero">
  <figure class="ink plate">
    <canvas role="img" aria-label="{c['ink_label']}"></canvas>
    <ol class="steps" aria-hidden="true">{''.join(f'<li>{x}</li>' for x in c['steps'])}</ol>
    <button class="pp" type="button" aria-pressed="false" aria-label="{c['pause']}" data-state="playing"></button>
    <p class="msg" role="status" hidden></p>
  </figure>
  <p class="kicker">{c['kicker']}</p>
  <h1>{c['h1']}</h1>
  <p class="lead">{c['lead']}</p>
  <p class="cta"><span>{t['soon']}</span><small>{t['iphone']}</small></p>
</section>
<section>
  <h2>{c['scenes_h']}</h2>
  <ul class="scenes">{scenes}</ul>
</section>
<section>
  <h2>{c['feat_h']}</h2>
  <div class="feats">{feats}</div>
</section>
<section class="tease">
  <h2>{c['pro_h']}</h2>
  <p>{c['pro_p']}</p>
  <div class="lutsec">
{lut_plate(lang, 'a', note=c['lut_note'])}
  </div>
  <a class="btn" href="{t['root']}pro">{c['pro_a']}</a>
</section>
</main>
{SCRIPT}"""
    page(lang, t["root"], c["title"], c["desc"], "soft", "auto", body)

# ---------------- Pro LP ----------------
PRO = {
 "ja": dict(
  title="Sotto Pro — 無音のまま、プロの道具を",
  desc="シャッター速度・ISO・フォーカス・ホワイトバランス。ピーキング、ゼブラ、ウェーブフォーム。ProRes と Log、LUT。シャッターの音を鳴らさないように作っています。",
  h1="無音のまま、<br>プロの道具を。",
  lead="露出もフォーカスも色も、自分で決める。確認の表示で合っているか見てから撮る。シャッターの音を鳴らさないように作っています。",
  groups=[
   ("EXPOSURE", "露出", ["シャッター速度・ISO を手動で（ビデオ）", "シャッター角度で表示", "露出計の値"]),
   ("FOCUS", "フォーカス", ["MF とフォーカスピーキング", "拡大して確認", "顔・体・犬猫の枠"]),
   ("COLOR", "色", ["色温度（K）とティント", "LUT（内蔵 20・.cube 読み込み）", "Log で記録しながら LUT で見る", "フォルスカラー・ゼブラ"]),
   ("SCOPES", "確認の表示", ["ヒストグラム（RGB）", "ウェーブフォーム", "水準器", "構図の線 13・枠 7"]),
   ("RECORD", "記録", ["ProRes 422 HQ・Apple Log", "4K 120・スロー 240", "ProRAW", "外部ストレージ・プロキシ", "デスクイーズ"]),
   ("AUDIO", "音", ["レベルメーターとゲイン", "外のマイク・AirPods", "スレート"]),
  ],
  note="使える機能は機種によって違います。写真の手動露出・AE ブラケット・Bayer RAW・フリッカー低減・ラックフォーカス・オープンゲートなどは、音が鳴らないことを実機で確かめてから加えます。",
  back="おまかせを見る",
  vf_cap="ライブのファインダーの見本。窓の光が差す机の静物。下のボタンで確認の表示を切り替え、ピントの位置を近い側から遠い側まで動かせます",
  vf_label="ファインダーの見本。窓の光が差す机の上の桃・カップ・レモン・ギンガムの布・緑の花瓶。押した所にピントが合います",
  clip="白とび", pause="動きを止める", pills_label="確認の表示", focus="フォーカス", near="近い", far="遠い", focus_label="フォーカス（近い〜遠い）",
  pills=[("peak", "フォーカスピーキング"), ("zebra", "ゼブラ"), ("false", "フォルスカラー"), ("hist", "ヒストグラム"), ("wave", "ウェーブフォーム")],
  legend_label="フォルスカラーの色",
  legend=[("#7333a6", "黒つぶれ 0–2.5"), ("#1f61e6", "暗い 2.5–10"), ("#33b84d", "18% の灰 40–50"), ("#f280a6", "肌 60–70"), ("#f2d926", "明るい 90–97"), ("#eb261f", "白とび 97–100")],
  howto="画面を押すと、そこにピントが合います。ピーキングの赤い縁はピントの合った所に付きます。ゼブラは明るさ 95% 以上の所。どの表示も、この画面に描いた画素から毎コマ計算しています。",
  lut_p="内蔵の 20 種類を、アプリと同じ式でこの画に当てています。画面を左右に引くと、元の画と比べられます。",
 ),
 "en": dict(
  title="Sotto Pro — Pro tools. Still silent.",
  desc="Shutter speed, ISO, focus, white balance. Peaking, zebras, waveform. ProRes, Log and LUTs. Built to shoot without the shutter sound.",
  h1="Pro tools.<br>Still silent.",
  lead="Set exposure, focus and color yourself. Check them on the scopes before you shoot. Built without the shutter sound. (The app's screens are in Japanese.)",
  groups=[
   ("EXPOSURE", "", ["Manual shutter speed and ISO (video)", "Shutter angle display", "Exposure meter"]),
   ("FOCUS", "", ["MF with focus peaking", "Punch-in magnifier", "Face, body and pet boxes"]),
   ("COLOR", "", ["Kelvin and tint", "LUTs (20 built in, .cube import)", "Record Log, monitor through a LUT", "False color and zebras"]),
   ("SCOPES", "", ["RGB histogram", "Waveform", "Level", "13 guides and 7 frames"]),
   ("RECORD", "", ["ProRes 422 HQ and Apple Log", "4K 120 and 240 fps slow motion", "ProRAW", "External storage and proxies", "Anamorphic desqueeze"]),
   ("AUDIO", "", ["Level meters and gain", "External mics and AirPods", "Slate"]),
  ],
  note="Available features depend on your iPhone model. Manual-exposure photos, AE bracketing, Bayer RAW, flicker reduction, rack focus, open gate and more will be added once they are confirmed silent on real devices.",
  back="See Auto",
  vf_cap="A live viewfinder sample: a still life on a table in window light. Use the buttons below to switch the monitoring tools and move the focus from near to far",
  vf_label="Viewfinder sample: a peach, a cup, a lemon, a gingham cloth and a green vase on a table in window light. Tap to focus there",
  clip="Clipped", pause="Pause animation", pills_label="Monitoring tools", focus="Focus", near="Near", far="Far", focus_label="Focus (near to far)",
  pills=[("peak", "Focus peaking"), ("zebra", "Zebras"), ("false", "False color"), ("hist", "Histogram"), ("wave", "Waveform")],
  legend_label="False color key",
  legend=[("#7333a6", "Crushed 0–2.5"), ("#1f61e6", "Dark 2.5–10"), ("#33b84d", "18% gray 40–50"), ("#f280a6", "Skin 60–70"), ("#f2d926", "Bright 90–97"), ("#eb261f", "Clipped 97–100")],
  howto="Tap the picture to focus there. Red peaking edges mark what is in focus. Zebras show areas above 95% brightness. Every overlay is computed each frame from the pixels drawn on this page.",
  lut_p="The 20 built-in LUTs, applied to this picture with the same math as the app. Drag across the picture to compare with the original.",
 ),
}

def pro_page(lang):
    c = PRO[lang]; t = T[lang]
    groups = "".join(
        f"<div><h3>{k}{(' <span>'+j+'</span>') if j else ''}</h3><ul>" + "".join(f"<li>{x}</li>" for x in xs) + "</ul></div>"
        for k, j, xs in c["groups"])
    pills = "".join(f'<button type="button" class="pill" data-k="{k}">{x}</button>' for k, x in c["pills"])
    legend = "".join(f'<li><i style="background:{col}"></i>{x}</li>' for col, x in c["legend"])
    body = f"""<main class="lp">
<section class="hero">
  <div class="top">
    <h1>{c['h1']}</h1>
    <div>
      <p class="lead">{c['lead']}</p>
      <p class="cta"><span>{t['soon']}</span><small>{t['iphone']}</small></p>
    </div>
  </div>
  <figure class="vf plate" aria-labelledby="vf-cap">
    <figcaption id="vf-cap" class="sr">{c['vf_cap']}</figcaption>
    <div class="screen">
      <canvas class="view" role="img" aria-label="{c['vf_label']}"></canvas>
      <div class="hudrow mono" aria-hidden="true"><div><span class="vf-focus">MF</span><span>f/1.78</span><span>ISO 400</span><span>1/50</span><span class="opt">5600K</span><span class="opt">EV 0</span><span class="vf-clip opt">{c['clip']} 0.0%</span></div><div><span class="on">● SILENT</span></div></div>
      <div class="af" aria-hidden="true"></div>
      <button class="pp" type="button" aria-pressed="false" aria-label="{c['pause']}" data-state="playing"></button>
      <p class="msg" role="status" hidden></p>
    </div>
    <div class="scopes" aria-hidden="true" hidden><canvas class="scope hist" hidden></canvas><canvas class="scope wave" hidden></canvas></div>
  </figure>
  <div class="tools">
    <div class="pills" role="group" aria-label="{c['pills_label']}">{pills}</div>
    <div class="focusctl"><span aria-hidden="true">{c['focus']}</span><span class="end" aria-hidden="true">{c['near']}</span><input id="focus" type="range" min="0" max="1000" step="1" aria-label="{c['focus_label']}"><span class="end" aria-hidden="true">{c['far']}</span></div>
  </div>
  <ul class="fc-legend mono" hidden aria-label="{c['legend_label']}">{legend}</ul>
  <p class="howto">{c['howto']}</p>
</section>
<section>
  <div class="spec">{groups}</div>
</section>
<section class="lutsec">
  <h2>LUT</h2>
  <p>{c['lut_p']}</p>
{lut_plate(lang, 'p')}
  <p class="note">{c['note']}</p>
</section>
<section class="tease">
  <a class="btn" href="{t['root']}">{c['back']}</a>
</section>
</main>
{SCRIPT}"""
    page(lang, t["root"] + "pro", c["title"], c["desc"], "pro", "pro", body)

# ---------------- ヘルプ ----------------
HELP = {
 "ja": ("Sotto ヘルプ", "Sotto の使い方。", [
  ("はじめに", ["初めて開くと、カメラの許可を聞かれます。写真アプリへの保存の許可は初めて撮ったとき、マイクの許可は初めて録画するときに聞きます。写真アプリへの保存を許可しないと、撮ったものを保存できません。マイクを許可しないと、ビデオは音なしで録れます。",
               "許可は iPhone の「設定」→「Sotto」でいつでも変えられます。"]),
  ("撮る", ["下のモードの列で、写真・ビデオ・書類などを選びます。対応する機種では、ポートレート・シネマティック・スロー・空間ビデオ・パノラマも並びます。",
            "シャッターは画面のボタンのほか、音量ボタン、カメラコントロール、AirPods（対応する機種と地域のみ）でも押せます。",
            "上の記録形式のボタンから、解像度（12MP・24MP・48MP）、ProRAW、縦横比、ビデオの解像度とフレームレート、HDR などを選びます。機種が対応しないものは出ません。"]),
  ("音を鳴らさないしくみ", ["日本で売られている iPhone でも、シャッターの音を鳴らさずに撮れるように作っています。海外で売られているモデルでは、使える場合は Apple が用意している正式な消音の仕組みも使います。",
            "iOS の更新で動きが変わる可能性があります。音が鳴ったときは、機種・iOS のバージョン・撮り方を添えて<a href=\"/support\">サポート</a>にお知らせください。",
            "人の迷惑になる撮影や、許可のない人の撮影、撮影が禁止された場所での撮影はしないでください。"]),
  ("おまかせと Pro", ["おまかせは、開いてすぐ撮れる簡単な画面です。写りや年代の写りもここで選べます。",
            "左上の「プロ」に切り替えると、シャッター速度・ISO・フォーカス・ホワイトバランスを手動で決められます。値を押すと、下に調整の帯が出ます。",
            "Pro では、フォーカスピーキング・ゼブラ・ヒストグラム・ウェーブフォーム・フォルスカラーなどの確認の表示と、LUT が使えます。"]),
  ("写り・年代の写り・LUT", ["右下の「写り」で、カメラ本体の画づくりとレンズの効果を組み合わせます。年代の写りは 60年代風からガラケー風まで。平成デジカメ風とガラケー風は、当時の大きさで小さく保存します。",
            "LUT は Pro のときに左下から選びます。内蔵の 20 種類のほか、ファイルアプリから .cube を読み込めます。"]),
  ("書類", ["書類モードで紙に向けると、四隅に枠が付きます。止めると自動で撮れます。まっすぐに直したページは写真アプリに保存し、PDF にして共有できます。"]),
  ("ロック画面から撮る", ["ロック画面・コントロールセンター・カメラコントロールに Sotto を置くと、ロックしたまま撮れます。ロック中に撮ったものも写真アプリに入ります。入れられないときは、いったん Sotto の中に置き、次に開いたときに移します。"]),
  ("撮ったものの保存先", ["写真とビデオは、ふだんは写真アプリの「Sotto」アルバムに入ります。アプリの中に別の複製は残しません。プロのビデオは、設定でファイルアプリや外部ストレージにも保存できます。",
            "写真アプリに保存できなかったビデオは、ファイルアプリの「Sotto」→「保存できなかったビデオ」に残ります。"]),
  ("困ったとき", ["<strong>画面が真っ暗</strong>：設定でカメラが許可されているか確かめてください。ほかのアプリがカメラを使っていると映りません。",
            "<strong>録画が止まった</strong>：空き容量が足りないか、本体が熱くなっています。設定の「数値を表示」をオンにすると、残りの時間が画面の下に出ます。",
            "<strong>撮影場所が付かない</strong>：設定の「撮影場所を記録」は初めはオフです。"]),
 ]),
 "en": ("Sotto Help", "How to use Sotto.", [
  ("Getting started", ["The app's screens are in Japanese; this help gives the on-screen Japanese labels in brackets. On first launch, Sotto asks for camera access. It asks to save to Photos the first time you shoot, and for the microphone the first time you record video. Without Photos access your shots can't be saved; without the microphone, videos are recorded without sound.",
               "You can change access any time in the iPhone Settings app → Sotto."]),
  ("Shooting", ["Choose Photo, Video, Document and more from the mode row. On supported models you'll also see Portrait, Cinematic, Slo-mo, Spatial video and Panorama.",
            "Besides the on-screen button, you can shoot with the volume buttons, Camera Control and AirPods (supported models and regions only).",
            "The format button at the top sets resolution (12, 24 or 48 MP), ProRAW, aspect ratio, video resolution and frame rate, HDR and more. Options your iPhone doesn't support are hidden."]),
  ("How silence works", ["Sotto is built to shoot without the shutter sound, including on iPhones sold in Japan. On iPhones sold outside Japan, it also uses Apple's official shutter-sound suppression where available.",
            "An iOS update may change this behavior. If you hear a sound, please tell <a href=\"/en/support\">Support</a> your model, iOS version and how you were shooting.",
            "Please don't photograph people without their permission or shoot where photography is prohibited."]),
  ("Auto and Pro", ["Auto is the simple screen: open and shoot. You can also pick Looks and Era looks here.",
            "Switch to Pro (プロ) at the top left to set shutter speed, ISO, focus and white balance yourself. Tap a value to open its adjustment strip.",
            "Pro adds focus peaking, zebras, histogram, waveform and false color, plus LUTs."]),
  ("Looks, Era looks and LUTs", ["“Looks” (写り) at the bottom right combines a camera body's rendering with a lens effect. Era looks range from the '60s to early flip phones; the 2000s compact and flip-phone looks are saved at their original small size.",
            "In Pro, pick a LUT at the bottom left: 20 are built in, and you can import .cube files from the Files app."]),
  ("Documents", ["In Document mode, a frame snaps to the page corners and shoots automatically when you hold still. Straightened pages go to Photos, and you can share them as a PDF."]),
  ("Shooting from the Lock Screen", ["Add Sotto to the Lock Screen, Control Center or Camera Control to shoot while locked. Shots taken while locked go to Photos; if that isn't possible, they wait inside Sotto and move to Photos the next time you open it."]),
  ("Where your shots go", ["Photos and videos normally go to the “Sotto” album in Photos, with no extra copy inside the app. In Pro, videos can also be saved to the Files app or external storage.",
            "A video that couldn't be saved to Photos is kept in the Files app under Sotto → 保存できなかったビデオ (Unsaved videos)."]),
  ("Troubleshooting", ["<strong>Black screen</strong>: check that camera access is on in Settings. The camera won't show while another app is using it.",
            "<strong>Recording stopped</strong>: storage is low or the iPhone is too warm. Turn on “Show values” (数値を表示) in Settings to see remaining time at the bottom.",
            "<strong>No location</strong>: “Record location” in Settings is off by default."]),
 ]),
}

def help_page(lang):
    title, desc, secs = HELP[lang]; t = T[lang]
    toc = "".join(f'<li><a href="#s{i}">{h}</a></li>' for i, (h, _) in enumerate(secs))
    body = "".join(f'<section id="s{i}"><h2>{h}</h2>' + "".join(f"<p>{p}</p>" for p in ps) + "</section>" for i, (h, ps) in enumerate(secs))
    page(lang, t["root"] + "help", title, desc, "doc", "help",
         f'<main class="doc"><h1>{title}</h1><ol class="toc">{toc}</ol>{body}</main>\n')

# ---------------- サポート ----------------
SUPPORT = {
 "ja": ("Sotto サポート", "Sotto のお問い合わせとよくある質問。", """
<h2>お問い合わせ</h2>
<div class="contact"><a href="mailto:info@seventh-well.com?subject=Sotto">info@seventh-well.com</a>
<p class="note">件名に「Sotto」と入れてください。iPhone の機種と iOS のバージョンを書いていただくと、調べるのが早くなります。</p></div>
<h2>よくある質問</h2>
<p><strong>使える iPhone は？</strong><br>iOS 27 以降の iPhone です。機種によって使えない機能（48MP、ProRAW、4K 120、スロー、空間ビデオ、前後同時撮影など）があり、使えないものはアプリに出ません。</p>
<p><strong>本当に音は鳴りませんか？</strong><br>日本の iPhone でも鳴らさずに撮れるように作っていますが、iOS の更新で変わる可能性があります。くわしくは<a href="/help#s2">ヘルプ</a>をご覧ください。</p>
<p><strong>写真やデータを外へ送りますか？</strong><br>送りません。アカウントの登録もありません。くわしくは<a href="/privacy">プライバシーポリシー</a>をご覧ください。</p>
<p><strong>以前の名前は？</strong><br>開発中は「しずかカメラ」という名前でした。</p>
<h2>使うときのお願い</h2>
<ul><li>人の迷惑になる撮影や、許可のない人の撮影はしないでください。</li><li>撮影が禁止されている場所では使わないでください。</li><li>盗撮など、法律や条例に反する使い方は禁止です。</li></ul>
<h2>利用条件</h2>
<p>本アプリの利用条件は、Apple の<a href="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/">標準のエンドユーザー使用許諾契約（英語）</a>に従います。</p>
"""),
 "en": ("Sotto Support", "Contact and FAQ for Sotto.", """
<h2>Contact</h2>
<div class="contact"><a href="mailto:info@seventh-well.com?subject=Sotto">info@seventh-well.com</a>
<p class="note">Please include “Sotto” in the subject, along with your iPhone model and iOS version.</p></div>
<h2>FAQ</h2>
<p><strong>Which iPhones are supported?</strong><br>iPhones running iOS 27 or later. Some features (48 MP, ProRAW, 4K 120, Slo-mo, Spatial video, front-and-back recording) depend on the model and are hidden when unsupported.</p>
<p><strong>Is it really silent?</strong><br>Sotto is built to shoot without the shutter sound, but iOS updates may change this. See <a href="/en/help#s2">Help</a>.</p>
<p><strong>Does it send my photos or data anywhere?</strong><br>No. There's no account either. See the <a href="/en/privacy">Privacy Policy</a>.</p>
<h2>Please shoot responsibly</h2>
<ul><li>Don't photograph people without their permission or in ways that bother others.</li><li>Don't use it where photography is prohibited.</li><li>Covert or illegal photography is prohibited.</li></ul>
<h2>Terms</h2>
<p>Use of the app is governed by Apple's <a href="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/">Standard End User License Agreement</a>.</p>
"""),
}

def support_page(lang):
    title, desc, html = SUPPORT[lang]; t = T[lang]
    page(lang, t["root"] + "support", title, desc, "doc", "support", f'<main class="doc"><h1>{title}</h1>{html}</main>\n')

# ---------------- プライバシー ----------------
PRIV = {
 "ja": ("Sotto プライバシーポリシー", "Sotto のプライバシーポリシー。", """
<p>Sotto（以下「本アプリ」。旧称：しずかカメラ）は、利用者の情報を集めません。</p>
<h2>1. 集める情報</h2>
<p>本アプリは、個人を特定できる情報、写真、ビデオ、撮影場所、使い方の記録などを、開発者や第三者へ送りません。アカウントの登録もありません。本アプリはインターネットに接続しません（お問い合わせのリンクを押したときに、メールアプリやブラウザが開くだけです）。</p>
<h2>2. 端末の中で使う情報</h2>
<ul>
<li><strong>カメラとマイク</strong>：写真とビデオを撮るために使います。</li>
<li><strong>写真ライブラリ</strong>：撮った写真とビデオを写真アプリに保存し、アプリの中で見返したり削除したりするために使います。</li>
<li><strong>位置情報</strong>：設定で「撮影場所を記録」をオンにしたときだけ、撮った写真とビデオに撮影場所を記録するために使います。初めはオフです。</li>
<li><strong>画面に写ったものの判定</strong>：顔・体・犬猫の枠、QR コードやバーコード、写真の中の文字、書類の四隅、構図のアドバイスなどは、端末の中の仕組み（Apple の Vision など）で判定します。画像を外へ送ることはありません。</li>
<li><strong>動きのセンサー</strong>：水準器、手ぶれの判定、三脚に置いたかどうかの判定に使います。記録はしません。</li>
<li><strong>外のマイク・AirPods・外部ストレージ</strong>：つないだときだけ、録音や保存先として使います。</li>
<li><strong>読み込んだ LUT（.cube）</strong>：利用者が選んだファイルを、本アプリの中に写して使います。外へは送りません。</li>
<li><strong>ロック画面から撮ったもの</strong>：いったん本アプリの中に置き、次に本アプリを開いたときに写真アプリへ移します。</li>
<li><strong>設定</strong>：選んだ設定は、端末の中に保存します。</li>
</ul>
<p>これらは端末の中だけで扱い、外へは送りません。使うかどうかは、iPhone の「設定」アプリでいつでも変えられます。</p>
<p>撮った写真とビデオは写真アプリ（またはファイルアプリ・外部ストレージ）に残り、そこで消せます。本アプリの中に置いたもの（設定・読み込んだ LUT・ロック中に撮って移す前のもの）は、本アプリを削除すると消えます。</p>
<h2>3. 第三者への提供</h2>
<p>本アプリは、利用者の情報を第三者に提供しません。広告、利用状況の解析、落ちたときの記録を集める外部の仕組みは入っていません。</p>
<p>Apple の「App Store」や「TestFlight」を通じて、Apple が利用者の同意のもとで集める情報（クラッシュの報告など）は、Apple のプライバシーポリシーに従います。開発者が受け取るのは、個人を特定しない形のものだけです。</p>
<h2>4. このポリシーを変えるとき</h2>
<p>内容を変えるときは、このページで知らせます。</p>
<h2>5. お問い合わせ</h2>
<div class="contact"><a href="mailto:info@seventh-well.com?subject=Sotto">info@seventh-well.com</a></div>
<p class="note">制定日：2026 年 12 月 11 日<br>改定日：2026 年 12 月 12 日（端末の中で使う情報を詳しく書き、アプリ名を Sotto に改めました）</p>
"""),
 "en": ("Sotto Privacy Policy", "Privacy policy for Sotto.", """
<p>Sotto (“the app”) does not collect any information about you.</p>
<h2>1. Information we collect</h2>
<p>The app does not send personal information, photos, videos, locations or usage records to the developer or anyone else. There is no account. The app does not connect to the internet (contact links only open your mail app or browser).</p>
<h2>2. Information used on your device</h2>
<ul>
<li><strong>Camera and microphone</strong>: to take photos and videos.</li>
<li><strong>Photo library</strong>: to save your photos and videos to Photos, and to view or delete them in the app.</li>
<li><strong>Location</strong>: only when you turn on “Record location” in Settings, to tag your photos and videos. Off by default.</li>
<li><strong>On-device recognition</strong>: face, body and pet boxes, QR codes and barcodes, text in photos, document edges and composition tips are detected on your iPhone (for example with Apple's Vision). Images are never sent anywhere.</li>
<li><strong>Motion sensors</strong>: for the level, camera-shake detection and tripod detection. Nothing is recorded.</li>
<li><strong>External mics, AirPods and external storage</strong>: used for recording or saving only when connected.</li>
<li><strong>Imported LUTs (.cube)</strong>: files you choose are copied into the app. They are not sent anywhere.</li>
<li><strong>Shots taken from the Lock Screen</strong>: kept inside the app until you next open it, then moved to Photos.</li>
<li><strong>Settings</strong>: stored on your device.</li>
</ul>
<p>All of this stays on your device. You can change access any time in the iPhone Settings app.</p>
<p>Your photos and videos stay in Photos (or the Files app or external storage), where you can delete them. Anything kept inside the app (settings, imported LUTs, shots waiting to move from the Lock Screen) is removed when you delete the app.</p>
<h2>3. Sharing with third parties</h2>
<p>The app does not share your information with anyone. It contains no advertising, analytics or third-party crash reporting.</p>
<p>Information Apple collects with your consent through the App Store or TestFlight (such as crash reports) is governed by Apple's privacy policy. The developer receives only non-identifying data.</p>
<h2>4. Changes</h2>
<p>Any changes will be posted on this page.</p>
<h2>5. Contact</h2>
<div class="contact"><a href="mailto:info@seventh-well.com?subject=Sotto">info@seventh-well.com</a></div>
<p class="note">Effective: December 11, 2026<br>Updated: December 12, 2026</p>
"""),
}

def privacy_page(lang):
    title, desc, html = PRIV[lang]; t = T[lang]
    page(lang, t["root"] + "privacy", title, desc, "doc", "privacy", f'<main class="doc"><h1>{title}</h1>{html}</main>\n')

if __name__ == "__main__":
    shutil.copyfile(SRC / "lp.js", OUT / "lp.js")
    SCRIPT = f'<script src="/lp.js?v={ver("lp.js")}" defer></script>\n'
    for lang in ("ja", "en"):
        auto_page(lang); pro_page(lang); help_page(lang); support_page(lang); privacy_page(lang)

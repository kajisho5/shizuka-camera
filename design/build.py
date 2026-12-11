#!/usr/bin/env python3
"""しずかカメラ Phase 0.5 — 案 A「ファインダー」を全画面に広げる生成スクリプト。

土台は design/options/build.py（3 案の比較用）。場面の絵と一部の記号はそこから読み込む。
決まりは /DESIGN.md、画面の一覧と状態は design/design-spec.md。

- カメラまわりの画面（S-01〜S-04）はシステムの外観にかかわらず暗い画面。ライト／ダークの区別がないので、
  Apple Watch と同じく名前に -light／-dark を付けない（設計書の「色」に理由を書いた）。
- ビューア・書類のまとめ・設定・初回案内（S-05〜S-08）はシステムの外観に従い、light と dark を別の色で描く。
- サンプルは架空の場面と架空の文書だけ。実在の人・場所・会社は使わない。

実行:
  python3 design/build.py
  python3 <hig-design-skill>/scripts/export_png.py design/mocks
  python3 <hig-design-skill>/scripts/check_mocks.py design/mocks
"""
import importlib.util
import math
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "mocks"

_spec = importlib.util.spec_from_file_location("opts", ROOT / "options" / "build.py")
opts = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(opts)
scene, grid, ic_silent, ic_gear, ic_flip, ic_warn, ic_level = (
    opts.scene, opts.grid, opts.ic_silent, opts.ic_gear, opts.ic_flip, opts.ic_warn, opts.ic_level)

FONT = "-apple-system, 'SF Pro Text', 'Hiragino Sans', 'Noto Sans JP', 'Noto Sans CJK JP', sans-serif"
NUM = "-apple-system, 'SF Pro Display', 'Hiragino Sans', 'Noto Sans JP', 'Noto Sans CJK JP', sans-serif"

# ---- カメラ画面の色（DESIGN.md）----
INK, DIM, FAINT, GROUND, SURF = "#FFFFFF", "#A1A1A6", "#5A5A5E", "#000000", "#1C1C1E"
REC, WARN, WARN_BG = "#FF453A", "#FFB340", "#2A2116"
PILL = "#0E0C0B"      # プレビューの上の丸いボタンの地
SCRIM = "#110E0D"     # プレビューの上の帯（黒 60%）を重ねた結果の色（壁の一番明るいところで計算）
SCRIM_LOW = "#251F1B"  # 画面下の下敷き（黒 60%）を毛布の一番明るいところに重ねた結果の色
SHEET = "#1C1C1E"      # 暗い画面のシート（手前の面）
SHEET_ROW = "#2C2C2E"

# ---- システムの外観に従う画面の色（light / dark）----
PAL = {
    "light": dict(BG="#F2F2F7", CELL="#FFFFFF", LABEL="#000000", SUB="#6C6C70", SEP="#C6C6C8",
                  ACC="#007AFF", ON="#34C759", OFFT="#E9E9EA", BAR="#F9F9F9", PHOTO_BG="#FFFFFF",
                  CHIP="#E5E5EA", DANGER="#D70015"),
    "dark": dict(BG="#000000", CELL="#1C1C1E", LABEL="#FFFFFF", SUB="#A1A1A6", SEP="#38383A",
                 ACC="#0A84FF", ON="#30D158", OFFT="#39393D", BAR="#1C1C1E", PHOTO_BG="#000000",
                 CHIP="#2C2C2E", DANGER="#FF6961"),
}


def T(x, y, s, size, fill=INK, weight=400, anchor="start", bg=GROUND, font=FONT, ls=None):
    l = f' letter-spacing="{ls}"' if ls is not None else ""
    return (f'<text x="{x}" y="{y}" font-family="{font}" font-size="{size}" font-weight="{weight}" '
            f'fill="{fill}" text-anchor="{anchor}" data-bg="{bg}"{l}>{escape(s)}</text>')


def doc(w, h, bg, body, title, island=None, home=True, home_fill=INK):
    s = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
         f'data-bg="{bg}"><title>{escape(title)}</title><rect width="{w}" height="{h}" fill="{bg}"/>{body}')
    if island:
        x, y, iw, ih = island
        s += f'<rect x="{x}" y="{y}" width="{iw}" height="{ih}" rx="{ih/2}" fill="#000"/>'
    if home:
        s += f'<rect x="{w/2-67}" y="{h-15}" width="134" height="5" rx="2.5" fill="{home_fill}"/>'
    return s + "</svg>"


W, H = 440, 956                     # iPhone 17 Pro Max（iphone-large）
ISLAND = (157, 11, 126, 37)

# ============================================================
# 記号（SF Symbols の代わりの線画。実装では括弧内の SF Symbols を使う）
# ============================================================


def ic_timer(cx, cy, c=INK):  # timer
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round">'
            f'<circle cx="{cx}" cy="{cy+1}" r="8.5"/><path d="M{cx} {cy+1} V{cy-4}"/><path d="M{cx-3} {cy-10} h6"/></g>')


def ic_torch(cx, cy, c=INK, on=False):  # flashlight.off.fill / flashlight.on.fill
    fill = c if on else "none"
    return (f'<g stroke="{c}" stroke-width="1.8" stroke-linejoin="round" fill="{fill}">'
            f'<path d="M{cx-6} {cy-10} h12 v4 l-3 4 v12 h-6 v-12 l-3 -4 z"/></g>'
            + (f'<circle cx="{cx}" cy="{cy+3}" r="1.5" fill="#000"/>' if on else f'<circle cx="{cx}" cy="{cy+3}" r="1.5" fill="{c}"/>'))


def ic_pip(cx, cy, c=INK):  # pip（前後同時の切り替え。外の枠＝後ろ、内の塗り＝前）
    return (f'<rect x="{cx-10}" y="{cy-8}" width="20" height="16" rx="3" fill="none" stroke="{c}" stroke-width="1.8"/>'
            f'<rect x="{cx-7}" y="{cy-5}" width="8" height="7" rx="1.5" fill="{c}"/>')


def ic_chev_left(x, y, c):  # chevron.left
    return f'<path d="M{x+7} {y-8} l-8 8 l8 8" fill="none" stroke="{c}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>'


def ic_xmark(cx, cy, c, s=6):  # xmark
    return (f'<path d="M{cx-s} {cy-s} L{cx+s} {cy+s} M{cx+s} {cy-s} L{cx-s} {cy+s}" stroke="{c}" '
            f'stroke-width="2.2" stroke-linecap="round"/>')


def ic_check(cx, cy, c, s=1.0):  # checkmark
    return (f'<path d="M{cx-7*s} {cy} l{5*s} {5*s} l{9*s} {-10*s}" fill="none" stroke="{c}" stroke-width="2.4" '
            f'stroke-linecap="round" stroke-linejoin="round"/>')


def ic_share(cx, cy, c):  # square.and.arrow.up
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="M{cx-6} {cy-3} h-3 v13 h18 v-13 h-3"/><path d="M{cx} {cy+3} V{cy-11}"/><path d="M{cx-4} {cy-7} l4 -4 l4 4"/></g>')


def ic_info(cx, cy, c):  # info.circle
    return (f'<circle cx="{cx}" cy="{cy}" r="10" fill="none" stroke="{c}" stroke-width="2"/>'
            f'<rect x="{cx-1.2}" y="{cy-2}" width="2.4" height="8" rx="1" fill="{c}"/><circle cx="{cx}" cy="{cy-5.5}" r="1.5" fill="{c}"/>')


def ic_trash(cx, cy, c):  # trash
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="M{cx-9} {cy-6} h18"/><path d="M{cx-3} {cy-6} v-3 h6 v3"/><path d="M{cx-7} {cy-6} l1 16 h12 l1 -16"/></g>')


def ic_text(cx, cy, c):  # text.viewfinder
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round">'
            f'<path d="M{cx-10} {cy-5} v-5 h5 M{cx+5} {cy-10} h5 v5 M{cx+10} {cy+5} v5 h-5 M{cx-5} {cy+10} h-5 v-5"/>'
            f'<path d="M{cx-5} {cy-3} h10 M{cx-5} {cy+1} h10 M{cx-5} {cy+5} h6"/></g>')


def ic_camslash(cx, cy, c, s=1.0):  # video.slash に近い camera.slash（実装では SF Symbols の camera.fill + slash）
    return (f'<g transform="translate({cx},{cy}) scale({s})" fill="none" stroke="{c}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round">'
            f'<path d="M-16 -8 h8 l3 -5 h10 l3 5 h8 v20 h-32 z"/><circle cx="0" cy="2" r="6"/><path d="M-20 -16 L20 18"/></g>')


def ic_doc(cx, cy, c):  # doc.text
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">'
            f'<path d="M{cx-8} {cy-11} h11 l5 5 v17 h-16 z"/><path d="M{cx-4} {cy-1} h8 M{cx-4} {cy+4} h8"/></g>')


def ic_lock(cx, cy, c):  # lock.fill
    return (f'<rect x="{cx-6}" y="{cy-2}" width="12" height="9" rx="2" fill="{c}"/>'
            f'<path d="M{cx-3.5} {cy-2} v-3 a3.5 3.5 0 0 1 7 0 v3" fill="none" stroke="{c}" stroke-width="1.8"/>')


def ic_qr(cx, cy, c):  # qrcode
    s = ""
    for dx, dy in ((-9, -9), (3, -9), (-9, 3)):
        s += f'<rect x="{cx+dx}" y="{cy+dy}" width="6" height="6" fill="none" stroke="{c}" stroke-width="1.8"/>'
    return s + f'<rect x="{cx+4}" y="{cy+4}" width="2.5" height="2.5" fill="{c}"/><rect x="{cx+7}" y="{cy+7}" width="2.5" height="2.5" fill="{c}"/>'


def ic_sun(cx, cy, c):  # sun.max.fill
    s = f'<circle cx="{cx}" cy="{cy}" r="4" fill="{c}"/>'
    for a in range(0, 360, 45):
        r = math.radians(a)
        s += (f'<line x1="{cx+7*math.cos(r):.1f}" y1="{cy+7*math.sin(r):.1f}" x2="{cx+10*math.cos(r):.1f}" '
              f'y2="{cy+10*math.sin(r):.1f}" stroke="{c}" stroke-width="1.8" stroke-linecap="round"/>')
    return s


def ic_photo(cx, cy, c, s=1.0):  # photo.on.rectangle
    return (f'<g transform="translate({cx},{cy}) scale({s})" fill="none" stroke="{c}" stroke-width="2" stroke-linejoin="round">'
            f'<rect x="-14" y="-10" width="28" height="20" rx="3"/><path d="M-12 8 l8 -8 l6 6 l4 -4 l6 6"/>'
            f'<circle cx="6" cy="-4" r="2.5" fill="{c}" stroke="none"/></g>')


def ic_shield(cx, cy, c):  # hand.raised（注意の記号）
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">'
            f'<path d="M{cx-6} {cy+10} v-12 M{cx-2} {cy-2} v-10 M{cx+2} {cy-2} v-11 M{cx+6} {cy} v-9"/>'
            f'<path d="M{cx-10} {cy+2} q0 12 10 12 q10 0 10 -10 v-6"/></g>')


def ic_lockphone(cx, cy, c):  # iphone（端末の中だけ）
    return (f'<rect x="{cx-8}" y="{cy-13}" width="16" height="26" rx="3.5" fill="none" stroke="{c}" stroke-width="2"/>'
            f'<rect x="{cx-3}" y="{cy-10}" width="6" height="2" rx="1" fill="{c}"/>')


def thumb(x, y, s=48, r=10, uid="t", empty=False, ring=None):
    if empty:
        return f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{r}" fill="{SURF}" stroke="{INK}" stroke-opacity="0.35" stroke-width="1.5"/>'
    b = (f'<defs><linearGradient id="th{uid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7B6656"/>'
         f'<stop offset="1" stop-color="#2E2520"/></linearGradient></defs>'
         f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{r}" fill="url(#th{uid})" stroke="{INK}" stroke-opacity="0.85" stroke-width="1.5"/>')
    if ring is not None:  # 仕上げ中の印（右下の小さな進み具合の輪）
        cx, cy = x + s - 4, y + s - 4
        b += f'<circle cx="{cx}" cy="{cy}" r="9" fill="#000"/><circle cx="{cx}" cy="{cy}" r="6" fill="none" stroke="{FAINT}" stroke-width="2"/>'
        a = math.radians(-90 + 360 * ring)
        b += (f'<path d="M{cx} {cy-6} A6 6 0 {1 if ring > .5 else 0} 1 {cx+6*math.cos(a):.1f} {cy+6*math.sin(a):.1f}" '
              f'fill="none" stroke="{INK}" stroke-width="2" stroke-linecap="round"/>')
    return b


def shutter(cx, cy, kind="photo", r=39, dim=False):
    op = ' opacity="0.45"' if dim else ""
    ring = f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="{INK}" stroke-width="4"/>'
    if kind == "stop":
        return ring + f'<rect x="{cx-14}" y="{cy-14}" width="28" height="28" rx="6" fill="{REC}"/>'
    if kind == "video":
        return ring + f'<circle cx="{cx}" cy="{cy}" r="{r-7}" fill="{REC}"/>'
    return f'<g{op}>' + ring + f'<circle cx="{cx}" cy="{cy}" r="{r-7}" fill="{INK}"/></g>'


def round_btn(cx, cy, icon, r=20, fill=SURF):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}"/>' + icon


def chip(cx, cy, text, fill=SURF, size=15, w=None, fg=INK):
    w = w or (len(text) * 8.6 + 30)
    return (f'<rect x="{cx-w/2}" y="{cy-17}" width="{w}" height="34" rx="17" fill="{fill}"/>'
            + T(cx, cy + 5, text, size, fg, 600, "middle", bg=fill, font=NUM))


def zoom_pill(cx, cy, items, sel, bg=PILL):
    n = len(items)
    gx = cx - (n * 44 + (n - 1) * 6) / 2
    b = f'<rect x="{gx-6}" y="{cy-26}" width="{n*44 + (n-1)*6 + 12}" height="52" rx="26" fill="{bg}"/>'
    for i, z in enumerate(items):
        x = gx + 22 + i * 50
        on = z == sel
        if on:
            b += f'<circle cx="{x}" cy="{cy}" r="20" fill="{SURF}"/>'
        b += T(x, cy + 5, z + ("×" if on else ""), 14 if on else 13, INK, 700 if on else 500, "middle",
               bg=SURF if on else bg, font=NUM)
    return b


MODES_ALL = ["書類", "ポートレート", "写真", "ビデオ", "スロー", "空間ビデオ"]


def mode_row(cy, sel, cx=220, bg=GROUND, width=440, size=15, modes=None):
    """選んでいるモードを中央に置いた横の列（はみ出す項目は描かない＝横にスクロールして出す）。"""
    MODES = modes or MODES_ALL
    gap = 26
    ws = [len(m) * size * 1.0 + (0 if m.isascii() else 0) for m in MODES]
    i0 = MODES.index(sel)
    xs = [0.0] * len(MODES)
    xs[i0] = cx
    for i in range(i0 + 1, len(MODES)):
        xs[i] = xs[i - 1] + ws[i - 1] / 2 + gap + ws[i] / 2
    for i in range(i0 - 1, -1, -1):
        xs[i] = xs[i + 1] - ws[i + 1] / 2 - gap - ws[i] / 2
    b = ""
    if bg != GROUND:  # プレビューの上に載るとき：Liquid Glass のカプセル（暗い面の塗りで近似）
        b += f'<rect x="12" y="{cy-22}" width="{width-24}" height="42" rx="21" fill="{bg}"/>'
    for m, x, w in zip(MODES, xs, ws):
        if x - w / 2 < 24 or x + w / 2 > width - 24:
            continue
        on = m == sel
        b += T(round(x, 1), cy, m, size, INK if on else DIM, 700 if on else 500, "middle", bg=bg)
    b += f'<circle cx="{cx}" cy="{cy+11}" r="2.5" fill="{INK}"/>'
    return b


# ============================================================
# LUT（色の変換表）
# ============================================================
# 内蔵の LUT は 6 つ（2026-12-10 利用者が決定）。自作のみ。
LUTS_BUILTIN = [("しずか", "色を抑えた落ち着いた色", "#6B7378"), ("あたたかい", "電球の下のような暖かい色", "#8A6A4A"),
                ("すずしい", "青に寄せた涼しい色", "#5C6F86"), ("フィルム", "少し色あせたフィルムのような色", "#8C8170"),
                ("くっきり", "明暗をはっきりさせる", "#4E5A52"), ("モノクロ", "白黒", "#777777")]
LUTS = [("なし", None)] + [(n, c) for n, _, c in LUTS_BUILTIN]


def lut_tint(x, y, w, h, name):
    """LUT を当てたプレビューの近似（色の薄い膜）。実装では CIColorCubeWithColorSpace で 1 コマずつ当てる。"""
    col = {"しずか": "#5F7C8A", "あたたかい": "#C08040", "モノクロ": "#808080"}.get(name)
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{col}" fill-opacity="0.28"/>' if col else ""


def lut_chip_w(name):
    return min(len("LUT") * 8.6 + 24 if name is None else 34 + len(name) * 13 + 24, 116)


def zoom_cx(items, lut_name, x0=16):
    """倍率のカプセルの中心。LUT ボタンと 12pt 以上空ける。"""
    pw = len(items) * 44 + (len(items) - 1) * 6 + 12
    return max(220, x0 + lut_chip_w(lut_name) + 12 + pw / 2)


def lut_chip(cy, name=None, x=16):
    """プレビュー左下の LUT ボタン。オンのときは白地に黒（ほかの切り替えと同じ）。"""
    label = f"LUT {name}" if name else "LUT"
    w = lut_chip_w(name)
    on = name is not None
    return chip(x + w / 2, cy, label, fill=INK if on else PILL, size=13, w=w, fg="#000" if on else INK)


def lut_picker(y, sel="しずか", strength=80):
    """LUT を選ぶ帯（LUT ボタンを押すと倍率のカプセルの位置に出る）。"""
    b = f'<rect x="12" y="{y}" width="416" height="150" rx="24" fill="{PILL}"/>'
    # 見本は横にスクロールする。右端で 6 つ目が切れて見えることで、続きがあると分かる
    b += f'<defs><clipPath id="lutclip"><rect x="12" y="{y}" width="416" height="100" rx="24"/></clipPath></defs><g clip-path="url(#lutclip)">'
    items = LUTS + [("読み込む", "add")]
    for i, (n, col) in enumerate(items):
        cx = 52 + i * 76
        if cx - 30 > 428:
            break
        if col is None:
            b += (f'<defs><linearGradient id="lutn" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7B6656"/>'
                  f'<stop offset="1" stop-color="#2E2520"/></linearGradient></defs>'
                  f'<rect x="{cx-26}" y="{y+14}" width="52" height="52" rx="12" fill="url(#lutn)"/>')
        elif col == "add":
            b += f'<rect x="{cx-26}" y="{y+14}" width="52" height="52" rx="12" fill="{SURF}"/>'
            b += f'<path d="M{cx} {y+30} v20 M{cx-10} {y+40} h20" stroke="{INK}" stroke-width="2.4" stroke-linecap="round"/>'
        else:
            b += f'<rect x="{cx-26}" y="{y+14}" width="52" height="52" rx="12" fill="{col}"/>'
        on = n == sel
        if on:
            b += f'<rect x="{cx-30}" y="{y+10}" width="60" height="60" rx="15" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        if cx + 30 <= 428:   # 右端で切れる見本は名前を出さない（スクロールすると出る）
            b += T(cx, y + 88, n, 12, INK if on else DIM, 700 if on else 500, "middle", bg=PILL)
    b += '</g>'
    # 強さ
    b += T(32, y + 128, "強さ", 13, DIM, 600, bg=PILL)
    b += T(408, y + 128, f"{strength}%", 13, INK, 600, "end", bg=PILL, font=NUM)
    x0, x1 = 72, 360
    xk = x0 + (x1 - x0) * strength / 100
    b += f'<line x1="{x0}" y1="{y+124}" x2="{x1}" y2="{y+124}" stroke="{FAINT}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<line x1="{x0}" y1="{y+124}" x2="{xk}" y2="{y+124}" stroke="{INK}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<circle cx="{xk}" cy="{y+124}" r="12" fill="{INK}"/>'
    return b


# ============================================================
# 写り（F19：カメラ本体とレンズの写り・疑似）
# ============================================================
# 名前は写りの特徴だけで付ける。メーカー名・製品名・型番・それを思わせる色や形は使わない（docs/02 F19）。
BODIES = [("ふんわり肌色", "肌を明るく、影をやわらかく", "#C9A08A"), ("硬めの報道", "明暗をはっきり、輪郭をくっきり", "#5A5F66"),
          ("澄んだ青空", "青と緑をあざやかに、少し涼しく", "#4F86B8"), ("深みの色", "暗い所を締めて、色を濃く", "#6A4038"),
          ("粒のフィルム", "細かい粒と、少しあせた色", "#8C8170")]
LENSES = [("35mm 街角風", "少し広め。四隅をわずかに暗く", "35"), ("50mm F1.4 風", "背景を大きくぼかす。四隅を少し暗く", "50"),
          ("やわらか人物風", "光をふわっとにじませ、背景をぼかす", "soft"), ("昔のレンズ風", "四隅を暗く、光のにじみと色のずれ", "old"),
          ("映画風ボケ", "縦長の楕円のボケと、横に伸びる光", "cine")]


def look_chip(cy, on=False, xr=424):
    """プレビュー右下の「写り」ボタン。本体かレンズを選んでいるあいだは白地に黒（ほかの切り替えと同じ）。"""
    w = 58
    return chip(xr - w / 2, cy, "写り", fill=INK if on else PILL, size=13, w=w, fg="#000" if on else INK)


def look_fx(x, y, w, h, uid):
    """写りを当てたプレビューの近似（四隅を暗く＋暖かい色の薄い膜）。実装では Core Image で 1 コマずつ当てる。"""
    return (f'<defs><radialGradient id="vg{uid}" cx="50%" cy="50%" r="72%"><stop offset="0.5" stop-color="#000" stop-opacity="0"/>'
            f'<stop offset="1" stop-color="#000" stop-opacity="0.72"/></radialGradient></defs>'
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#D9A070" fill-opacity="0.13"/>'
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#vg{uid})"/>')


def lens_swatch(x, y, kind, uid, s=52, r=12):
    """レンズの見本（暗い面に、ボケの形と四隅の暗さを図で示す。写真や製品の絵は使わない）。"""
    k = s / 52
    b = (f'<defs><clipPath id="lc{uid}"><rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{r}"/></clipPath>'
         f'<radialGradient id="lg{uid}" cx="50%" cy="50%" r="70%"><stop offset="{0.75 if kind == "35" else 0.45}" stop-color="#000" stop-opacity="0"/>'
         f'<stop offset="1" stop-color="#000" stop-opacity="{0.95 if kind == "old" else 0.7}"/></radialGradient></defs>'
         f'<g clip-path="url(#lc{uid})"><rect x="{x}" y="{y}" width="{s}" height="{s}" fill="#4A4038"/>')
    discs = {"35": [(16, 18, 5), (34, 30, 4), (22, 38, 3)], "50": [(17, 19, 9), (35, 31, 8), (20, 39, 6)],
             "soft": [(19, 21, 11), (35, 34, 10)], "old": [(17, 19, 8), (35, 31, 7), (21, 39, 5)],
             "cine": [(16, 22, 6), (30, 30, 6), (42, 20, 5)]}[kind]
    for dx, dy, rr in discs:
        if kind == "cine":
            b += f'<ellipse cx="{x+dx*k}" cy="{y+dy*k}" rx="{rr*k*0.62}" ry="{rr*k*1.5}" fill="#E8C9A0" fill-opacity="0.6"/>'
        elif kind == "old":
            b += f'<circle cx="{x+dx*k}" cy="{y+dy*k}" r="{rr*k}" fill="#E8C9A0" fill-opacity="0.2" stroke="#E8C9A0" stroke-opacity="0.75" stroke-width="{1.6*k}"/>'
        else:
            b += f'<circle cx="{x+dx*k}" cy="{y+dy*k}" r="{rr*k}" fill="#E8C9A0" fill-opacity="{0.35 if kind == "soft" else 0.6}"/>'
    if kind == "cine":
        b += f'<rect x="{x}" y="{y+37*k}" width="{s}" height="{2.4*k}" fill="#9CC4E8" fill-opacity="0.8"/>'
    if kind == "soft":
        b += f'<rect x="{x}" y="{y}" width="{s}" height="{s}" fill="#FFFFFF" fill-opacity="0.12"/>'
    b += f'<rect x="{x}" y="{y}" width="{s}" height="{s}" fill="url(#lg{uid})"/></g>'
    return b


LOOK_H = 206   # 「写り」の帯の高さ


def look_picker(y, tab="本体", body="ふんわり肌色", lens="50mm F1.4 風", strength=100, note=None, lens_off=False, uid="lk"):
    """「写り」を選ぶ帯。上の切り替えで「本体／レンズ」を選び、見本の列・説明の 1 行・強さ。形は LUT の帯にそろえる。
    lens_off：レンズの写りを使えない撮り方（同時撮影）のとき。見本を薄くし、理由を文で出す。"""
    b = f'<rect x="12" y="{y}" width="416" height="{LOOK_H}" rx="24" fill="{PILL}"/>'
    b += seg(y + 12, ["本体", "レンズ"], tab, x=24, w=392, bg=SURF)
    b += f'<defs><clipPath id="lkclip{uid}"><rect x="12" y="{y+52}" width="416" height="92"/></clipPath></defs><g clip-path="url(#lkclip{uid})">'
    off = lens_off and tab == "レンズ"
    rows = [("なし", None, None)] + (BODIES if tab == "本体" else LENSES)
    sel = None if off else (body if tab == "本体" else lens)
    for i, (n, _, key) in enumerate(rows):
        cx = 56 + i * 96
        if cx - 26 > 428:
            break
        g = ""
        if key is None:   # なし（当てない）：今の景色の見本
            g += (f'<defs><linearGradient id="lkn{uid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7B6656"/>'
                  f'<stop offset="1" stop-color="#2E2520"/></linearGradient></defs>'
                  f'<rect x="{cx-26}" y="{y+60}" width="52" height="52" rx="12" fill="url(#lkn{uid})"/>')
        elif tab == "本体":
            g += f'<rect x="{cx-26}" y="{y+60}" width="52" height="52" rx="12" fill="{key}"/>'
            if n == "粒のフィルム":   # 粒の見本（点）
                for k in range(14):
                    g += f'<circle cx="{cx-20 + (k*17) % 41}" cy="{y+66 + (k*29) % 41}" r="1.1" fill="#000" fill-opacity="0.35"/>'
        else:
            g += lens_swatch(cx - 26, y + 60, key, f"{uid}{i}")
        b += f'<g opacity="0.35">{g}</g>' if off and key is not None else g
        on = (n == sel) or (off and key is None)
        if on:
            b += f'<rect x="{cx-30}" y="{y+56}" width="60" height="60" rx="15" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        if cx + 30 <= 428:   # 右端で切れる見本は名前を出さない（スクロールすると出る）
            b += T(cx, y + 134, n, 12, INK if on else DIM, 700 if on else 500, "middle", bg=PILL)
    b += '</g>'
    if note is None:
        note = dict((n, d) for n, d, _ in BODIES + LENSES).get(body if tab == "本体" else lens, "")
    b += T(32, y + 160, note, 13, INK if off else DIM, 500, bg=PILL)
    # 強さ（本体・レンズそれぞれに持つ。今の切り替えの側の強さ）
    b += T(32, y + 190, "強さ", 13, DIM, 600, bg=PILL)
    if off:
        b += T(408, y + 190, "―", 13, DIM, 600, "end", bg=PILL, font=NUM)
        b += f'<line x1="72" y1="{y+186}" x2="344" y2="{y+186}" stroke="{FAINT}" stroke-width="4" stroke-linecap="round"/>'
        return b
    b += T(408, y + 190, f"{strength}%", 13, INK, 600, "end", bg=PILL, font=NUM)
    x0, x1 = 72, 344
    xk = x0 + (x1 - x0) * strength / 100
    b += f'<line x1="{x0}" y1="{y+186}" x2="{x1}" y2="{y+186}" stroke="{FAINT}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<line x1="{x0}" y1="{y+186}" x2="{xk}" y2="{y+186}" stroke="{INK}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<circle cx="{xk}" cy="{y+186}" r="12" fill="{INK}"/>'
    return b


# ============================================================
# 年代の写り（F20：本体の一覧に「年代」の並びを足す）
# ============================================================
# 名前は「〜年代風」「〜風」まで。メーカー・製品・フィルムの銘柄を思わせる色の組み合わせや形は使わない（docs/02 F20）。
# (名前, 説明, 見本の地の色, 日付を写し込めるか)
ERAS = [("60年代風", "あせた暖色、強い粒、四隅を暗く", "#B39572", False),
        ("70年代風", "黄から橙のかぶり、黒が浮く、中くらいの粒", "#C98E3C", False),
        ("80年代風", "こってりした色、強い赤", "#B8303E", True),
        ("90年代風", "使い捨てカメラ風。緑のかぶり、硬い明暗", "#6F8F5E", True),
        ("平成デジカメ風", "約 3MP で保存。輪郭が強く、青寄り", "#7FA7CF", True),
        ("ガラケー風", "0.3MP で保存。ざらつき、浅い色", "#878C82", False)]
DATE_ORANGE = "#FF8A1F"


def era_swatch(x, y, name, uid, s=52, r=12):
    """年代の見本（色の四角に、その年代の特徴を図で重ねる：粒・四隅の暗さ・画素のます目）。"""
    col = dict((n, c) for n, _, c, _ in ERAS)[name]
    k = s / 52
    b = (f'<defs><clipPath id="ec{uid}"><rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{r}"/></clipPath>'
         f'<radialGradient id="ev{uid}" cx="50%" cy="50%" r="70%"><stop offset="0.45" stop-color="#000" stop-opacity="0"/>'
         f'<stop offset="1" stop-color="#000" stop-opacity="0.75"/></radialGradient></defs>'
         f'<g clip-path="url(#ec{uid})"><rect x="{x}" y="{y}" width="{s}" height="{s}" fill="{col}"/>')
    if name == "80年代風":   # こってりした色：赤と濃い青緑の 2 色
        b += f'<path d="M{x} {y+s} L{x+s} {y+s*0.35} V{y+s} Z" fill="#1F5C6B"/>'
    if name == "90年代風":   # 中央だけ明るい（フラッシュの硬さ）
        b += f'<circle cx="{x+s/2}" cy="{y+s/2}" r="{s*0.22}" fill="#E8F0D8" fill-opacity="0.55"/>'
    if name in ("平成デジカメ風", "ガラケー風"):   # 画素のます目
        n = 4 if name == "平成デジカメ風" else 3
        c = s / n
        for i in range(n):
            for j in range(n):
                if (i * 3 + j * 5) % 4 in (0, 1):
                    op = 0.10 + ((i + j) % 3) * 0.08
                    b += f'<rect x="{x+j*c:.1f}" y="{y+i*c:.1f}" width="{c:.1f}" height="{c:.1f}" fill="#FFF" fill-opacity="{op:.2f}"/>'
    grain = {"60年代風": 26, "70年代風": 18, "80年代風": 8, "90年代風": 14, "ガラケー風": 22}.get(name, 0)
    for i in range(grain):
        b += f'<circle cx="{x + ((i*17) % 47 + 3)*k:.1f}" cy="{y + ((i*29) % 47 + 3)*k:.1f}" r="{1.1*k:.1f}" fill="#000" fill-opacity="0.38"/>'
    if name in ("60年代風", "90年代風", "70年代風"):
        b += f'<rect x="{x}" y="{y}" width="{s}" height="{s}" fill="url(#ev{uid})"/>'
    return b + '</g>'


def seg7(xr, yb, text, h, color=DATE_ORANGE):
    """7 セグメント風の数字（右端 xr、下端 yb、高さ h）。数字の形は自前の線（書体を使わない）。"""
    w, t, gap = h * 0.55, h * 0.13, h * 0.28
    segs = {"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd",
            "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg"}
    # 幅を先に測って右寄せにする
    widths = [(t * 1.2 if ch == "'" else gap if ch == " " else w) for ch in text]
    x = xr - sum(widths) - h * 0.12 * (len(text) - 1)
    out = []
    for ch, cw in zip(text, widths):
        if ch == "'":
            out.append(f'M{x+t*0.6:.1f} {yb-h:.1f} L{x:.1f} {yb-h*0.72:.1f}')
        elif ch in segs:
            top, mid, bot, l, r = yb - h, yb - h / 2, yb, x, x + w
            P = {"a": (l, top, r, top), "b": (r, top, r, mid), "c": (r, mid, r, bot), "d": (l, bot, r, bot),
                 "e": (l, mid, l, bot), "f": (l, top, l, mid), "g": (l, mid, r, mid)}
            for sg in segs[ch]:
                x1, y1, x2, y2 = P[sg]
                # 角を少し空けて 7 本の線に見せる
                if x1 == x2:
                    out.append(f'M{x1:.1f} {y1 + t*0.7:.1f} L{x2:.1f} {y2 - t*0.7:.1f}')
                else:
                    out.append(f'M{x1 + t*0.7:.1f} {y1:.1f} L{x2 - t*0.7:.1f} {y2:.1f}')
        x += cw + h * 0.12
    d = " ".join(out)
    # 数字の周りのわずかなにじみ（光が漏れたような縁）＋本体の線
    return (f'<path d="{d}" fill="none" stroke="{color}" stroke-opacity="0.28" stroke-width="{t*2.6:.1f}" stroke-linecap="round"/>'
            f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{t:.1f}" stroke-linecap="round"/>')


DATE_TEXT = "'26 12 11"   # 書式：'年(下 2 桁) 月 日（2 桁）。架空ではなく今日の日付の形の見本


def era_raster(kind, x, y, w, h, uid):
    """年代の写りを当てたプレビューの近似。場面の絵をいったん画像にして、色・粒・四隅・画素を落とす処理を当てて埋め込む。
    粒と画素のます目は、モックの大きさで見えるように誇張している（実際の効果の大きさではない）。"""
    import base64
    import io
    import cairosvg
    import numpy as np
    from PIL import Image, ImageFilter
    sc = 2
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="{x} {y} {w} {h}">'
           f'{scene(x, y, w, h, "r" + uid)}</svg>')
    im = Image.open(io.BytesIO(cairosvg.svg2png(bytestring=svg.encode(), scale=sc))).convert("RGB")
    W_, H_ = im.size
    rng = np.random.default_rng(7)
    if kind == "60年代風":
        im = im.filter(ImageFilter.GaussianBlur(1.2))
    a = np.asarray(im).astype(np.float32) / 255
    lum = (a * [0.299, 0.587, 0.114]).sum(2, keepdims=True)

    def sat(a, f):
        l = (a * [0.299, 0.587, 0.114]).sum(2, keepdims=True)
        return l + (a - l) * f

    def vign(a, stops, center=0.0):
        yy, xx = np.mgrid[0:H_, 0:W_]
        r = np.sqrt(((xx - W_ / 2) / (W_ / 2)) ** 2 + ((yy - H_ / 2) / (H_ / 2)) ** 2) / 1.414
        m = 1 - stops * np.clip((r - 0.35) / 0.65, 0, 1) ** 1.6 + center * np.clip(1 - r / 0.4, 0, 1)
        return a * m[..., None]

    def grain(a, amt, size):
        n = rng.normal(0, 1, (H_ // size + 1, W_ // size + 1)).astype(np.float32)
        n = np.kron(n, np.ones((size, size), np.float32))[:H_, :W_]
        return a + amt * n[..., None]

    if kind == "60年代風":
        a = a * [1.10, 1.0, 0.80]
        a = sat(a, 0.72)
        a = 0.08 + a * 0.86
        a = vign(a, 0.75)
        a = grain(a, 0.07, 3)
    elif kind == "70年代風":
        a = a + (1 - lum) * [0.07, 0.05, -0.03] + lum * [0.12, 0.04, -0.08]
        a = sat(a, 0.9)
        a = 0.11 + a * 0.86
        a = vign(a, 0.35)
        a = grain(a, 0.045, 2)
    elif kind == "80年代風":
        a = sat(a * [1.12, 0.97, 0.98], 1.55)
        a = (a - 0.5) * 1.12 + 0.48
        a = grain(a, 0.02, 2)
    elif kind == "90年代風":
        a = a + (1 - lum) * [-0.02, 0.06, -0.01]
        a = (a - 0.5) * 1.18 + 0.5
        a = vign(a, 0.85, center=0.25)
        a = grain(a, 0.035, 2)
    elif kind in ("平成デジカメ風", "ガラケー風"):
        if kind == "平成デジカメ風":
            a = sat(a * [0.84, 0.98, 1.22], 1.12) + [0.0, 0.01, 0.05]
            a = np.clip(a * 1.25, 0, 1)        # 明るい所を丸めずに飛ばす
            block = 2 * sc                      # 誇張：1 画素を 2pt で描く
        else:
            a = sat(a, 0.68)
            a = 0.06 + a * 0.92
            block = 4 * sc
        sw, sh = W_ // block, H_ // block
        small = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((sw, sh), Image.LANCZOS)
        if kind == "平成デジカメ風":
            small = small.filter(ImageFilter.UnsharpMask(radius=1.2, percent=260, threshold=0))
            q = 30
        else:
            s = np.asarray(small).astype(np.float32) / 255
            s = s + rng.normal(0, 0.07, s.shape).astype(np.float32)
            small = Image.fromarray((np.clip(s, 0, 1) * 255).astype(np.uint8))
            small = small.filter(ImageFilter.UnsharpMask(radius=1, percent=120, threshold=0))
            q = 12
        buf = io.BytesIO()
        small.save(buf, "JPEG", quality=q)     # ブロック状の圧縮のあと
        small = Image.open(io.BytesIO(buf.getvalue())).convert("RGB")
        im = small.resize((W_, H_), Image.NEAREST)
        a = np.asarray(im).astype(np.float32) / 255
    out = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    buf = io.BytesIO()
    out.save(buf, "JPEG", quality=88)
    data = base64.b64encode(buf.getvalue()).decode()
    return f'<image x="{x}" y="{y}" width="{w}" height="{h}" href="data:image/jpeg;base64,{data}"/>'


ERA_ITEMS = [("なし", None, None)] + [(n, "いま", c) for n, _, c in BODIES] + [(n, "年代", None) for n, *_ in ERAS]
ERA_BASE_H = 224   # 本体の帯（「いま」「年代」の見出しの行を足した高さ）
ERA_DATE_H = 40    # 日付の行（80年代風・90年代風・平成デジカメ風のときだけ）


def era_picker(y, sel, scroll, date_on=None, strength=100, uid="er"):
    """「写り」の帯の「本体」側に、「いま」と「年代」の並びを 1 つの横の列で並べた形（F20）。
    列の上に小さな見出し（いま／年代）。見出しは列といっしょに動き、今見えている並びの見出しは左端に残る（押し出される）。
    date_on：None なら日付の行を出さない。True／False でスイッチを描く。"""
    has_date = date_on is not None
    H_ = ERA_BASE_H + (ERA_DATE_H if has_date else 0)
    b = f'<rect x="12" y="{y}" width="416" height="{H_}" rx="24" fill="{PILL}"/>'
    b += seg(y + 12, ["本体", "レンズ"], "本体", x=24, w=392, bg=SURF)
    b += (f'<defs><clipPath id="eclip{uid}"><rect x="12" y="{y+52}" width="416" height="112"/></clipPath></defs>'
          f'<g clip-path="url(#eclip{uid})">')
    xs = [56 + i * 96 - scroll for i in range(len(ERA_ITEMS))]
    first_era = 1 + len(BODIES)
    # 並びの境目の細い縦線
    dx = xs[first_era] - 48
    b += f'<line x1="{dx}" y1="{y+80}" x2="{dx}" y2="{y+132}" stroke="{FAINT}" stroke-width="1"/>'
    sy = y + 80
    for i, (n, grp, col) in enumerate(ERA_ITEMS):
        cx = xs[i]
        if cx + 30 < 12 or cx - 30 > 428:
            continue
        if grp is None:
            g = (f'<defs><linearGradient id="ern{uid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7B6656"/>'
                 f'<stop offset="1" stop-color="#2E2520"/></linearGradient></defs>'
                 f'<rect x="{cx-26}" y="{sy}" width="52" height="52" rx="12" fill="url(#ern{uid})"/>')
        elif grp == "いま":
            g = f'<rect x="{cx-26}" y="{sy}" width="52" height="52" rx="12" fill="{col}"/>'
            if n == "粒のフィルム":   # 粒の見本（点。F19 の帯と同じ）
                for k in range(14):
                    g += f'<circle cx="{cx-20 + (k*17) % 41}" cy="{sy+6 + (k*29) % 41}" r="1.1" fill="#000" fill-opacity="0.35"/>'
        else:
            g = era_swatch(cx - 26, sy, n, f"{uid}{i}")
        b += g
        if n == sel:
            b += f'<rect x="{cx-30}" y="{sy-4}" width="60" height="60" rx="15" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        if cx - 30 >= 12 and cx + 30 <= 428:   # 端で切れる見本は名前を出さない
            on = n == sel
            b += T(cx, sy + 74, n, 12, INK if on else DIM, 700 if on else 500, "middle", bg=PILL)
    b += '</g>'
    # 見出し（いま／年代）：並びの頭に付き、左端（x 32）に残る。次の見出しが来ると押し出される
    era_x = xs[first_era] - 26
    now_x = min(max(xs[1] - 26, 32), era_x - 12 - 26)
    if now_x >= 24:
        b += T(now_x, y + 70, "いま", 11, DIM, 600, bg=PILL)
    b += T(max(era_x, 32), y + 70, "年代", 11, DIM, 600, bg=PILL)
    desc = dict((n, d) for n, d, *_ in ERAS)
    desc.update((n, d) for n, d, _ in BODIES)
    b += T(32, y + 180, desc.get(sel, ""), 13, DIM, 500, bg=PILL)
    yy = y + 210
    if has_date:
        b += T(32, yy, "日付を写し込む", 15, INK, 500, bg=PILL)
        b += T(152, yy, "'26 12 11", 13, DIM, 500, bg=PILL, font=NUM)
        b += toggle(345, yy - 19, date_on, dict(ON="#30D158", OFFT="#39393D"))
        yy += ERA_DATE_H
    b += T(32, yy, "強さ", 13, DIM, 600, bg=PILL)
    b += T(408, yy, f"{strength}%", 13, INK, 600, "end", bg=PILL, font=NUM)
    x0, x1 = 72, 344
    xk = x0 + (x1 - x0) * strength / 100
    b += f'<line x1="{x0}" y1="{yy-4}" x2="{x1}" y2="{yy-4}" stroke="{FAINT}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<line x1="{x0}" y1="{yy-4}" x2="{xk}" y2="{yy-4}" stroke="{INK}" stroke-width="4" stroke-linecap="round"/>'
    b += f'<circle cx="{xk}" cy="{yy-4}" r="12" fill="{INK}"/>'
    return b, H_


DATE_LIFT = 26   # 日付がオンのあいだ、プレビューの下の行（LUT・倍率・写り）を上げて日付を隠さない


def camera_era(state):
    """F20 年代の写り。state:
    era：「写り」の帯の本体で、年代の並びに送って 80年代風を選んだ（日付の行が出る。最初はオフ）
    era-heisei：平成デジカメ風を選び、日付をオンにした（帯を開いたまま）
    era-heisei-on：同じ選び方で帯を閉じた（プレビューに日付、記録形式は HEIF 3MP）"""
    sel = "80年代風" if state == "era" else "平成デジカメ風"
    date_on = state != "era"
    fmt = "HEIF 3MP" if sel == "平成デジカメ風" else "HEIF 48MP"
    zooms = ["0.5", "1", "2", "4"] if sel == "平成デジカメ風" else ["0.5", "1", "2"]
    b = era_raster(sel, 0, PY, 440, PH, state)
    if state == "era-heisei-on":
        b += grid(0, PY, 440, PH) + ic_level(220, 405)
    if date_on:   # 保存と同じ位置・大きさ（短い辺の 3.2%、端から 4%）
        b += seg7(440 - 440 * 0.04, PY + PH - 440 * 0.04, DATE_TEXT, 440 * 0.032)
    b += top_row(fmt, ratio="4:3")
    zy = 660 - (DATE_LIFT if date_on else 0)
    if state in ("era", "era-heisei"):
        H_ = ERA_BASE_H + ERA_DATE_H
        pk, _ = era_picker(zy - 38 - H_, sel, scroll=500 if sel == "80年代風" else 768, date_on=date_on, uid=state)
        b += pk + lut_chip(zy) + look_chip(zy, on=True)
    else:
        b += zoom_pill(zoom_cx(zooms, None), zy, zooms, "1") + lut_chip(zy) + look_chip(zy, on=True)
    b += mode_row(760, "写真")
    b += thumb(40, 812, uid="a") + shutter(220, 836) + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


def era_list(mode):
    """S-10 写りの一覧を下へ送り、「年代」の節を出した形（F20）。上にレンズの最後の行が少し見える。"""
    p = sheet_pal(mode)
    b = ""
    # レンズの節の最後の行（上はナビゲーションの下に隠れている）
    b += f'<rect x="16" y="60" width="408" height="116" rx="14" fill="{p["CELL"]}"/>'
    n, sub, key = LENSES[-1]
    b += lens_swatch(32, 128, key, f"s10e{mode}", s=36, r=8)
    b += T(84, 143, n, 17, p["LABEL"], 400, bg=p["CELL"])
    b += T(84, 163, sub, 13, p["SUB"], 400, bg=p["CELL"])
    # ナビゲーション（下に送ったので、内容の上に重なる）
    b += f'<rect x="0" y="0" width="440" height="112" fill="{p["BG"]}"/>'
    b += f'<line x1="0" y1="112" x2="440" y2="112" stroke="{p["SEP"]}" stroke-width="0.6"/>'
    b += status_bar(p)
    b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
    b += T(220, 90, "写り", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    y = 188
    b += T(32, y + 18, "年代（色・粒・画質・日付）", 13, p["SUB"], 600, bg=p["BG"])
    y += 28
    b += f'<rect x="16" y="{y}" width="408" height="{len(ERAS)*60}" rx="14" fill="{p["CELL"]}"/>'
    for i, (n, sub, _, _) in enumerate(ERAS):
        ry = y + i * 60
        if i:
            b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
        b += era_swatch(32, ry + 12, n, f"s10{mode}{i}", s=36, r=8)
        b += T(84, ry + 27, n, 17, p["LABEL"], 400, bg=p["CELL"])
        b += T(84, ry + 47, sub, 13, p["SUB"], 400, bg=p["CELL"])
    y += len(ERAS) * 60 + 12
    for k, ln in enumerate(["年代の写りは「本体」の 1 つです。いまの本体とは同時に",
                            "選べません。レンズと LUT とは重ねられます。",
                            "平成デジカメ風は約 3MP、ガラケー風は 0.3MP の写真で",
                            "保存します。ビデオは 1080p で記録し、見た目だけを",
                            "当時の画質にします。",
                            "80年代風・90年代風・平成デジカメ風では、撮った日付を",
                            "右下に写し込めます（カメラ画面の「写り」で選びます）。",
                            "平成デジカメ風とガラケー風は、ポートレートと",
                            "シネマティックでは使えません。"]):
        b += T(32, y + 14 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
    return b


# ============================================================
# 場面：書類（机の上の紙。架空の見本の文書）
# ============================================================

def doc_scene(x, y, w, h, uid, quad=None):
    q = quad or [(x + w*0.17, y + h*0.16), (x + w*0.84, y + h*0.12), (x + w*0.88, y + h*0.83), (x + w*0.12, y + h*0.86)]
    pts = " ".join(f"{a:.1f},{b:.1f}" for a, b in q)
    b = (f'<defs><linearGradient id="desk{uid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#4A3B30"/>'
         f'<stop offset="1" stop-color="#2A211B"/></linearGradient><clipPath id="dc{uid}"><rect x="{x}" y="{y}" width="{w}" height="{h}"/></clipPath></defs>'
         f'<g clip-path="url(#dc{uid})"><rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#desk{uid})"/>'
         f'<polygon points="{pts}" fill="#E4DED3"/>')
    # 紙の中の行（文字ではなく灰色の線。読める文章は描かない）
    (x0, y0), (x1, y1), (x2, y2), (x3, y3) = q
    for i in range(14):
        t = 0.12 + i * 0.055
        if i in (0,):
            lw, th, col = 0.45, 5, "#6E665C"
        else:
            lw, th, col = 0.78 - (0.25 if i % 5 == 4 else 0), 2.4, "#A39B90"
        ax, ay = x0 + (x3 - x0) * t, y0 + (y3 - y0) * t
        bx, by = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
        sx, sy = ax + (bx - ax) * 0.1, ay + (by - ay) * 0.1
        ex, ey = ax + (bx - ax) * (0.1 + lw), ay + (by - ay) * (0.1 + lw)
        b += f'<line x1="{sx:.1f}" y1="{sy:.1f}" x2="{ex:.1f}" y2="{ey:.1f}" stroke="{col}" stroke-width="{th}" stroke-linecap="round"/>'
    b += "</g>"
    return b, q


def quad_overlay(q, label=None):
    pts = " ".join(f"{a:.1f},{b:.1f}" for a, b in q)
    b = f'<polygon points="{pts}" fill="{INK}" fill-opacity="0.10" stroke="{INK}" stroke-width="3" stroke-linejoin="round"/>'
    for a, c in q:
        b += f'<circle cx="{a:.1f}" cy="{c:.1f}" r="6" fill="{INK}"/>'
    return b


# ============================================================
# S-01 カメラ（写真）・S-02 カメラ（ビデオ系）— iPhone 17 Pro Max
# ============================================================
PY, PH = 112, 587          # 4:3 のプレビュー（y 112〜699）


def top_row(fmt, right=("timer", "torch", "gear"), torch_on=False, timer_on=False, over_preview=False, ratio=None):
    """上の 1 行：左に無音の印（ボタンではない状態の表示）、記録形式（押すと S-03）と縦横比（押すたびに次の比へ）、
    右に小さなボタン。"""
    bg = "#2B2420" if over_preview else GROUND
    b = ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600, bg=bg)
    fw = len(fmt) * 8.6 + 24
    b += chip(96 + fw / 2, 79, fmt, w=fw)
    if ratio:
        rw = len(ratio) * 8.6 + 24
        b += chip(96 + fw + 8 + rw / 2, 79, ratio, w=rw)
    xs = {3: (300, 352, 404), 2: (352, 404), 1: (404,)}[len(right)]  # 見た目 40pt、間 12pt
    for kind, x in zip(right, xs):
        if kind == "timer":
            b += round_btn(x, 79, ic_timer(x, 78, "#000" if timer_on else INK), fill=INK if timer_on else SURF)
        elif kind == "torch":
            b += round_btn(x, 79, ic_torch(x, 79, "#000" if torch_on else INK, on=torch_on), fill=INK if torch_on else SURF)
        elif kind == "gear":
            b += round_btn(x, 79, ic_gear(x, 79))
        elif kind in ("pip", "pip_on"):
            on = kind == "pip_on"
            b += round_btn(x, 79, ic_pip(x, 79, "#000" if on else INK), fill=INK if on else SURF)
    return b


def hud_top(y, items, x0=16, x1=424):
    """数値の帯（上）。プレビューの上端に黒 60% の帯を敷く。"""
    b = f'<rect x="{x0}" y="{y+6}" width="{x1-x0}" height="34" rx="17" fill="{PILL}"/>'
    n = len(items)
    step = (x1 - x0) / n
    for i, (lab, val) in enumerate(items):
        x = x0 + step * i + 8
        b += T(x, y + 27, lab, 11, DIM, 500, bg=PILL)
        b += T(x + len(lab) * 7.2 + 6 if lab.isascii() else x + len(lab) * 11 + 6, y + 28, val, 15, INK, 600, bg=PILL, font=NUM)
    return b


def hud_bottom(y, left, right, bg=GROUND, right_fill=DIM):
    b = ""
    if bg != GROUND:  # プレビューの上に載るときはカプセルに入れる
        b += f'<rect x="16" y="{y-20}" width="408" height="28" rx="14" fill="{bg}"/>'
    return b + T(28, y, left, 13, INK, 600, bg=bg, font=NUM) + T(412, y, right, 13, right_fill, 500, "end", bg=bg, font=NUM)


def camera_photo(state=""):
    """S-01。state: '' / hud / portrait / lock / qr / timer / burst / empty / ax5 / noperm / front24
    F19：look（「写り」の帯・本体）/ look-lens（帯・レンズ）/ lookon（当てている）/ look-raw（ProRAW。LUT と写りのボタンが出ない）"""
    if state == "noperm":
        return camera_noperm()
    b = ""
    fmt = "HEIF 48MP"
    zooms, zsel = ["0.5", "1", "2"], "1"   # 48MP のあいだは 0.5／1／2 倍だけ（F3）
    if state in ("portrait", "portrait-look"):
        fmt, zooms, zsel = "HEIF・深度", ["1", "2"], "1"
    if state == "hud24":
        fmt, zooms = "HEIF 24MP", ["0.5", "1", "2", "4"]
    ratio = {"r45": "4:5", "r11": "1:1", "r169": "16:9"}.get(state, "4:3")
    looks = state in ("look", "look-lens", "lookon", "portrait-look")
    if state == "look-raw":
        fmt = "ProRAW 48MP"
    if state == "portrait-look":
        # プレビューにも背景のボケ（F19 段階 2 のプレビュー。近似）：猫の外側に薄い膜をかけて明暗の差を減らし、
        # 明かりを大きな柔らかい玉に置き換える（書き出しの道具がぼかしの効果を描けないので、形で近似する）
        b += scene(0, PY, 440, PH, "p")
        cat = "M110 470 L118 452 L132 404 L152 432 L168 402 L182 446 A122 64 0 1 1 110 486 Z"
        b += (f'<defs><radialGradient id="pbd"><stop offset="0" stop-color="#E8C9A0" stop-opacity="0.55"/>'
              f'<stop offset="0.8" stop-color="#E8C9A0" stop-opacity="0.35"/><stop offset="1" stop-color="#E8C9A0" stop-opacity="0"/></radialGradient></defs>'
              f'<path d="M0 {PY} H440 V{PY+PH} H0 Z {cat}" fill="#3A2D25" fill-opacity="0.55" fill-rule="evenodd"/>'
              f'<circle cx="352" cy="217" r="46" fill="url(#pbd)"/><circle cx="110" cy="200" r="30" fill="url(#pbd)" opacity="0.6"/>'
              f'<circle cx="62" cy="265" r="40" fill="url(#pbd)" opacity="0.5"/>')
    else:
        b += scene(0, PY, 440, PH, "p")
    # 縦横比の切り抜き枠（縦持ち）。枠の外は暗くして、写らない範囲だと分かるようにする
    cx0, cy0, cw, ch = {"4:3": (0, PY, 440, PH), "4:5": (0, PY + 18.5, 440, 550), "1:1": (0, PY + 73.5, 440, 440),
                        "16:9": (54.9, PY, 330.2, PH)}[ratio]
    if ratio != "4:3":
        for mx, my, mw, mh in ((0, PY, 440, cy0 - PY), (0, cy0 + ch, 440, PY + PH - cy0 - ch),
                               (0, PY, cx0, PH), (cx0 + cw, PY, 440 - cx0 - cw, PH)):
            if mw > 0.5 and mh > 0.5:
                b += f'<rect x="{mx:.1f}" y="{my:.1f}" width="{mw:.1f}" height="{mh:.1f}" fill="#000" fill-opacity="0.7"/>'
        b += f'<rect x="{cx0:.1f}" y="{cy0:.1f}" width="{cw:.1f}" height="{ch:.1f}" fill="none" stroke="{INK}" stroke-opacity="0.6" stroke-width="1"/>'
    lut = "しずか" if state in ("lut", "luton") else None
    if lut:
        b += lut_tint(0, PY, 440, PH, lut)
    if looks:
        b += look_fx(0, PY, 440, PH, "p")
    if state not in ("portrait", "portrait-look", "qr", "lock", "lut", "look", "look-lens"):
        b += grid(cx0, cy0, cw, ch)
    if state not in ("qr", "lut", "look", "look-lens"):
        b += ic_level(220, 405)
    b += top_row(fmt, timer_on=(state == "timer"), ratio=None if state == "look-raw" else ratio)
    hud = state in ("hud", "hud24")
    if hud:
        b += hud_top(PY, [("ISO", "125"), ("SS", "1/60"), ("WB", "4200K"), ("EV", "±0.0")])
    zy = min(660, cy0 + ch - 34)   # 倍率のカプセルは切り抜く枠の内側に置く
    if state == "portrait":
        # 被写体の枠（四隅のかぎ）と、ぼかしの状態
        fx, fy, fw, fh = 92, 470, 260, 150
        for (cx, cy, dx, dy) in [(fx, fy, 1, 1), (fx+fw, fy, -1, 1), (fx, fy+fh, 1, -1), (fx+fw, fy+fh, -1, -1)]:
            b += f'<path d="M{cx+18*dx} {cy} H{cx} V{cy+18*dy}" fill="none" stroke="{INK}" stroke-width="2.5" stroke-linecap="round"/>'
        b += chip(220, 150, "被写体を見つけました", fill=PILL, size=13, w=176)
    if state == "lock":
        # タップした位置の枠＋ AE/AF ロック、横に明るさのつまみ
        fx, fy = 190, 520
        b += f'<rect x="{fx-40}" y="{fy-40}" width="80" height="80" fill="none" stroke="{INK}" stroke-width="2"/>'
        b += f'<line x1="{fx+58}" y1="{fy-60}" x2="{fx+58}" y2="{fy+60}" stroke="{INK}" stroke-width="1.5"/>'
        b += ic_sun(fx + 58, fy - 12, INK)
        b += f'<rect x="152" y="136" width="136" height="32" rx="16" fill="{PILL}"/>' + ic_lock(172, 151, INK)
        b += T(186, 157, "AE/AF ロック", 13, INK, 600, bg=PILL)
    if state == "qr":
        # QR のバナー（プレビューの下寄り、倍率の上）
        by = 560
        b += f'<rect x="16" y="{by}" width="408" height="64" rx="18" fill="{SHEET}"/>'
        b += round_btn(48, by + 32, ic_qr(48, by + 32, INK), r=18, fill=SHEET_ROW)
        b += T(76, by + 27, "QR コード・Web サイト", 12, DIM, 500, bg=SHEET)
        b += T(76, by + 47, "example.com/menu", 15, INK, 600, bg=SHEET)
        b += f'<rect x="252" y="{by+14}" width="76" height="36" rx="18" fill="{SHEET_ROW}"/>' + T(290, by + 37, "コピー", 15, INK, 600, "middle", bg=SHEET_ROW)
        b += f'<rect x="336" y="{by+14}" width="76" height="36" rx="18" fill="{INK}"/>' + T(374, by + 37, "開く", 15, "#000", 600, "middle", bg=INK)
        b += f'<path d="M150 210 h-20 v20 M290 210 h20 v20 M150 370 h-20 v-20 M290 370 h20 v-20" fill="none" stroke="{INK}" stroke-width="3" stroke-linecap="round"/>'
        b += '<rect x="160" y="236" width="120" height="110" rx="6" fill="#E4DED3"/>'
        for i in range(5):
            for j in range(5):
                if (i * 7 + j * 3) % 4 != 0:
                    b += f'<rect x="{172 + j*19}" y="{246 + i*18}" width="14" height="14" fill="#2A221D"/>'
    if state == "timer":
        b += f'<circle cx="220" cy="405" r="64" fill="{PILL}"/>'
        b += T(220, 432, "3", 76, INK, 300, "middle", bg=PILL, font=NUM)
        b += chip(220, 150, "タイマー 3 秒", fill=PILL, size=13, w=126)
    if state == "burst":
        b += chip(220, 150, "連写 12 枚", fill=PILL, size=15, w=120)
    if state == "lut":
        # 帯は LUT ボタンの上に出す。LUT ボタンは見えたまま残り、もう一度押すと帯が閉じる
        b += lut_picker(486) + lut_chip(zy, lut)
    elif state in ("look", "look-lens"):
        # 「写り」の帯も LUT の帯と同じく、ボタンの行の上に出す。倍率は隠し、LUT と写りのボタンは残す
        if state == "look":
            b += look_picker(zy - 38 - LOOK_H, "本体")
        else:
            b += look_picker(zy - 38 - LOOK_H, "レンズ", note="倍率を 2 倍に。背景のボケはポートレートで")
        b += lut_chip(zy, lut) + look_chip(zy, on=True)
    else:
        lx = max(16, cx0 + 8)   # 切り抜く枠の内側に置く
        b += zoom_pill(zoom_cx(zooms, lut, lx), zy, zooms, zsel)
        if state not in ("noperm", "look-raw"):
            b += lut_chip(zy, lut, x=lx)
        if state in ("lookon", "portrait-look"):
            b += look_chip(zy, on=True)
    if hud:
        b += hud_bottom(724, "残り 2,418 枚" if state == "hud" else "残り 4,960 枚", "水平 0.3°")
    if state == "ax5":
        b += mode_row(760, "写真")
        # 大きな内容の表示（長押しした部品を拡大して見せるシステムの表示）
        b += f'<rect x="90" y="330" width="260" height="180" rx="22" fill="{SHEET}"/>'
        b += T(220, 440, "ビデオ", 53, INK, 600, "middle", bg=SHEET)
        b += T(220, 486, "（ビデオを長押し中）", 13, DIM, 500, "middle", bg=SHEET)
    else:
        b += mode_row(760, "ポートレート" if state in ("portrait", "portrait-look") else "写真")
    if state == "empty":
        b += thumb(40, 812, empty=True)
    elif state == "burst":
        b += thumb(40, 812, uid="b", ring=0.6)
    else:
        b += thumb(40, 812, uid="a")
    b += shutter(220, 836, dim=(state == "burst")) + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


def camera_noperm():
    b = top_row("HEIF 48MP", right=("gear",))
    b += f'<rect x="0" y="{PY}" width="440" height="{PH}" fill="{SURF}"/>'
    b += ic_camslash(220, 330, DIM, 1.6)
    b += T(220, 410, "カメラを使えません", 22, INK, 700, "middle", bg=SURF)
    b += T(220, 444, "設定アプリで、しずかカメラに", 15, DIM, 400, "middle", bg=SURF)
    b += T(220, 466, "カメラの使用を許可してください。", 15, DIM, 400, "middle", bg=SURF)
    b += f'<rect x="115" y="496" width="210" height="50" rx="25" fill="{INK}"/>'
    b += T(220, 527, "設定アプリを開く", 17, "#000", 600, "middle", bg=INK)
    b += mode_row(760, "写真")
    b += thumb(40, 812, uid="n") + shutter(220, 836, dim=True) + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


VY = 106  # ビデオのプレビュー（16:9 = 440×782、y 106〜888。下の操作はプレビューの上に重ねる）


def front_inset(x, y, w=128, h=170):
    """前面カメラの小窓（F16）。人の形は顔の描き込みのない抽象的な形（実在の人物ではない）。"""
    return (f'<defs><clipPath id="pipc"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="16"/></clipPath></defs>'
            f'<g clip-path="url(#pipc)"><rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#3A3029"/>'
            f'<circle cx="{x+w*0.5}" cy="{y+h*0.42}" r="{w*0.2}" fill="#8C7B6E"/>'
            f'<ellipse cx="{x+w*0.5}" cy="{y+h*1.02}" rx="{w*0.42}" ry="{h*0.34}" fill="#6E6057"/></g>'
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="16" fill="none" stroke="{INK}" stroke-width="2"/>')


def ic_swap(cx, cy, c=INK):  # rectangle.2.swap の近似（2 つの枠と入れ替えの矢印）
    return (f'<rect x="{cx-11}" y="{cy-9}" width="12" height="10" rx="2" fill="none" stroke="{c}" stroke-width="1.8"/>'
            f'<rect x="{cx-1}" y="{cy-1}" width="12" height="10" rx="2" fill="{c}"/>')


def camera_video(state=""):
    """S-02。state: '' / hud / rec / rec-hud / warn / slow / spatial
    F19：lookon（写りを当てたビデオ）/ dual-look（同時撮影で帯のレンズを開いた。レンズは使えない）"""
    dual = state.startswith("dual")
    rec = state.startswith("rec") or state == "warn" or state == "dual-rec"
    hud = state.endswith("hud") or state == "hud"
    b = scene(0, VY, 440, 782, "v")
    b += ic_level(220, 497)
    fmt = {"slow": "1080p 240", "spatial": "空間 1080p 30", "luton": "4K 60 SDR", "dual": "同時 1080p 30",
           "lookon": "4K 30 SDR", "dual-look": "同時 1080p 30", "look-limit": "4K 60 SDR"}.get(state, "4K 60 HDR")
    if rec:
        b += ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600)
        b += f'<rect x="160" y="62" width="120" height="34" rx="17" fill="{REC}"/>'
        b += T(220, 85, "00:12:48", 17, INK, 600, "middle", bg=REC, font=NUM)
        b += round_btn(404, 79, ic_torch(404, 79))
    elif state in ("slow", "spatial"):
        b += top_row(fmt, right=("torch", "gear"))   # スロー・空間ビデオでは同時撮影は使えない（F16）
    else:
        b += top_row(fmt, right=("pip_on" if dual else "pip", "torch", "gear"))
    if dual:
        # 小窓は左上が既定。押すと置き場所のメニュー（4 隅）。録画中も動かせ、動かした位置がそのまま記録される
        b += front_inset(24, VY + 20)   # 待機中と録画中で同じ位置（跳ばない）
    if hud:
        b += hud_top(VY if not state == "warn" else 160, [("ISO", "200"), ("SS", "1/120"), ("WB", "4200K"), ("記録", "HEVC")])
    if state == "warn":
        b += f'<rect x="16" y="114" width="408" height="44" rx="22" fill="{WARN_BG}"/>'
        b += ic_warn(34, 128) + T(60, 142, "空き容量が少なくなっています　残り約 14 分", 15, WARN, 600, bg=WARN_BG)
    if state == "spatial":
        b += chip(220, 150, "2 つのカメラで記録します", fill=PILL, size=13, w=196)
    zy = 680 if hud else 700
    if state == "luton":
        b += lut_tint(0, VY, 440, 782, "しずか")
    if state == "lookon":
        b += look_fx(0, VY, 440, 782, "v")
    vl = "しずか" if state == "luton" else None
    vz = ["0.5", "1", "2", "4"] if state not in ("spatial", "slow") else (["1"] if state == "spatial" else ["0.5", "1"])
    if dual:
        vz = ["0.5", "1", "2"]   # 後ろのカメラだけ倍率を変える。選べる倍率は実機で確かめてから決める（F16）
    if not rec and state not in ("slow", "spatial"):   # スロー・空間ビデオでは LUT を使わない（2026-12-10 決定）。録画中は記録形式と同じく出さない（LUT を当てて録っているときは名前を押せない表示で残す。S-02-rec は LUT なし）
        b += lut_chip(zy, vl)
    if state == "dual-look":   # 帯を開いているあいだ倍率は隠す（LUT の帯と同じ）
        b += look_picker(zy - 38 - LOOK_H, "レンズ", lens_off=True,
                         note="同時撮影のあいだ、レンズの写りは使えません。") + look_chip(zy, on=True)
    elif state == "look-limit":   # 録画の前に決まる：その解像度・fps で間に合わない見本は薄くし、理由を文で出す
        b += look_picker(zy - 38 - LOOK_H, "レンズ", lens_off=True, uid="lim",
                         note="4K 60 では使えません（4K 30 まで）。") + look_chip(zy, on=True)
    else:
        b += zoom_pill(zoom_cx(vz, vl) if not rec and state not in ("slow", "spatial") else 220, zy, vz, "1")
    if state == "lookon":
        b += look_chip(zy, on=True)
    if hud:
        b += hud_bottom(738, "残り 1 時間 52 分" if not rec else "残り 1 時間 39 分", "水平 0.3°", bg=PILL)
    if not rec:
        b += mode_row(768, {"slow": "スロー", "spatial": "空間ビデオ"}.get(state, "ビデオ"), bg=PILL)
        # 同時撮影のあいだ、右のボタンはカメラの切り替えではなく「前後の入れ替え」（大きい画面と小窓を入れ替える）
        b += thumb(40, 836 - 24, uid="v") + shutter(220, 836, "video") + round_btn(376, 836, ic_swap(376, 836) if dual else ic_flip(376, 836), r=24)
    else:
        # 録画中：左は静止画のボタン（録画中の静止画、10MP）、中央は停止、右は無し（録画中はカメラを切り替えない）
        b += f'<circle cx="64" cy="836" r="26" fill="{SURF}"/><circle cx="64" cy="836" r="16" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        b += shutter(220, 836, "stop")
        if dual:   # 録画中も前後を入れ替えられる（入れ替えた結果がそのまま記録される）
            b += round_btn(376, 836, ic_swap(376, 836), r=24)
    return b


# ============================================================
# S-03 記録形式のシート（暗い画面の上のシート）
# ============================================================

def sheet_frame(top, title):
    b = f'<rect x="0" y="0" width="{W}" height="{H}" fill="#000" fill-opacity="0.5"/>'
    b += f'<rect x="0" y="{top}" width="{W}" height="{H-top+40}" rx="34" fill="{SHEET}"/>'
    b += f'<rect x="200" y="{top+7}" width="40" height="5" rx="2.5" fill="{FAINT}"/>'
    b += round_btn(44, top + 44, ic_xmark(44, top + 44, INK), r=22, fill=SHEET_ROW)
    b += T(220, top + 50, title, 17, INK, 600, "middle", bg=SHEET)
    return b


def option_rows(y, rows, x=16, w=408):
    """rows: (title, sub, checked)"""
    b = f'<rect x="{x}" y="{y}" width="{w}" height="{len(rows)*62}" rx="14" fill="{SHEET_ROW}"/>'
    for i, (t, s, on) in enumerate(rows):
        ry = y + i * 62
        if i:
            b += f'<line x1="{x+16}" y1="{ry}" x2="{x+w}" y2="{ry}" stroke="{FAINT}" stroke-width="0.8"/>'
        b += T(x + 16, ry + 27, t, 17, INK, 400, bg=SHEET_ROW)
        b += T(x + 16, ry + 48, s, 13, DIM, 400, bg=SHEET_ROW, font=NUM)
        if on:
            b += ic_check(x + w - 28, ry + 31, INK)
    return b


def seg(y, items, sel, x=16, w=408, bg=SHEET_ROW):
    n = len(items)
    b = f'<rect x="{x}" y="{y}" width="{w}" height="36" rx="18" fill="{bg}"/>'
    cw = w / n
    for i, it in enumerate(items):
        cx = x + cw * i + cw / 2
        on = it == sel
        if on:
            b += f'<rect x="{x + cw*i + 3}" y="{y+3}" width="{cw-6}" height="30" rx="15" fill="#636366"/>'
        b += T(cx, y + 23, it, 15, INK, 600 if on else 500, "middle", bg="#636366" if on else bg, font=NUM)
    return b


def format_sheet(kind):
    b = camera_photo() if kind == "photo" else camera_video()
    if kind == "photo":
        top = 300
        b += sheet_frame(top, "写真の記録形式")
        b += option_rows(top + 84, [
            ("HEIF 24MP", "5712 × 4284", False),
            ("HEIF 48MP", "8064 × 6048", True),
            ("ProRAW 12MP", "4032 × 3024・DNG", False),
            ("ProRAW 48MP", "8064 × 6048・DNG・1 枚 約 55 MB", False),
        ])
        b += T(32, top + 360, "48MP のあいだ、倍率は 0.5・1・2 倍になります。", 13, DIM, 400, bg=SHEET)
        b += T(32, top + 380, "望遠（4 倍）を使うときは 24MP で記録します。", 13, DIM, 400, bg=SHEET)
        b += T(32, top + 420, "縦横比（縦持ちの形）", 13, DIM, 600, bg=SHEET)
        b += seg(top + 432, ["4:3", "4:5", "1:1", "16:9"], "4:3")
        b += T(32, top + 492, "4:5 は 6048 × 7560（約 46MP）で記録します。", 13, DIM, 400, bg=SHEET, font=NUM)
        b += T(32, top + 512, "ProRAW は 4:3 だけです。", 13, DIM, 400, bg=SHEET)
        b += T(32, top + 550, "シャッター", 13, DIM, 600, bg=SHEET)
        b += seg(top + 562, ["1 枚", "連写"], "1 枚")
    else:
        top = 250
        b += sheet_frame(top, "ビデオの記録形式")
        y = top + 92
        for lab, items, sel in (("解像度", ["4K", "1080p"], "4K"), ("フレームレート", ["24", "30", "60", "120"], "60"),
                                ("色", ["SDR", "HDR"], "HDR"), ("形式", ["HEVC", "ProRes・Log"], "HEVC")):
            b += T(32, y, lab, 13, DIM, 600, bg=SHEET)
            b += seg(y + 12, items, sel)
            y += 84
        b += T(32, y + 4, "HDR は Dolby Vision で記録します。", 13, DIM, 400, bg=SHEET)
        b += T(32, y + 24, "ProRes・Log は 4K 30fps までです。", 13, DIM, 400, bg=SHEET)
        b += T(32, y + 44, "1080p では 30fps まで、スローは 240fps です。", 13, DIM, 400, bg=SHEET)
        # マイク（F17）。押すとシートの中でマイクの一覧（S-03-mic）へ進む
        my = y + 66
        b += f'<rect x="16" y="{my}" width="408" height="52" rx="14" fill="{SHEET_ROW}"/>'
        b += T(32, my + 33, "マイク", 17, INK, 400, bg=SHEET_ROW)
        b += T(384, my + 33, "USB-C マイク", 17, DIM, 400, "end", bg=SHEET_ROW)
        b += f'<path d="M398 {my+20} l6 6 l-6 6" fill="none" stroke="{DIM}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
        b += T(32, my + 96, "残り 1 時間 52 分（4K 60 HDR）", 15, INK, 600, bg=SHEET, font=NUM)
    return b


def mic_sheet():
    """S-03-mic マイクを選ぶ（記録形式のシートの中で進む画面。F17）。"""
    b = camera_video()
    top = 250
    b += f'<rect x="0" y="0" width="{W}" height="{H}" fill="#000" fill-opacity="0.5"/>'
    b += f'<rect x="0" y="{top}" width="{W}" height="{H-top+40}" rx="34" fill="{SHEET}"/>'
    b += f'<rect x="200" y="{top+7}" width="40" height="5" rx="2.5" fill="{FAINT}"/>'
    b += round_btn(44, top + 44, ic_chev_left(40, top + 44, INK), r=22, fill=SHEET_ROW)
    b += T(220, top + 50, "マイク", 17, INK, 600, "middle", bg=SHEET)
    y = top + 84
    b += option_rows(y, [
        ("内蔵マイク（自動）", "向きに合わせて端末が選びます", False),
        ("内蔵マイク・画面側", "自分の声を録るとき", False),
        ("内蔵マイク・カメラ側", "撮っている先の音を録るとき", False),
        ("USB-C マイク", "接続中", True),
        ("Bluetooth マイク", "音質が下がることがあります", False),
        ("音声なし", "音を記録しません", False),
    ])
    y += 6 * 62 + 28
    for k, ln in enumerate(["選んだマイクが外れたら内蔵マイク（自動）に戻し、", "画面の上で知らせます。録画中は切り替えられません。"]):
        b += T(32, y + k * 20, ln, 13, DIM, 400, bg=SHEET)
    return b


# ============================================================
# S-04 書類モード
# ============================================================

def camera_document(state="auto"):
    b, q = doc_scene(0, PY, 440, PH, "d")
    b += quad_overlay(q)
    b += ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600)
    # 自動／手動（セグメント）
    b += f'<rect x="150" y="62" width="140" height="34" rx="17" fill="{SURF}"/>'
    auto = state == "auto"
    b += f'<rect x="{153 if auto else 222}" y="65" width="65" height="28" rx="14" fill="#636366"/>'
    b += T(185, 85, "自動", 15, INK, 700 if auto else 500, "middle", bg="#636366" if auto else SURF)
    b += T(255, 85, "手動", 15, INK, 500 if auto else 700, "middle", bg=SURF if auto else "#636366")
    b += round_btn(404, 79, ic_gear(404, 79))
    if auto:
        b += chip(220, 660, "そのまま動かさないでください", fill=PILL, size=15, w=250)
    b += mode_row(760, "書類")
    # 左：撮ったページ（3 枚）、中央：シャッター（自動のときは輪だけ＝押しても撮れる）、右：完了
    for i in range(3):
        b += f'<rect x="{40 + i*4}" y="{812 - i*4}" width="40" height="52" rx="4" fill="#E4DED3" stroke="#000" stroke-width="1"/>'
    b += f'<circle cx="92" cy="806" r="11" fill="{INK}"/>' + T(92, 811, "3", 13, "#000", 700, "middle", bg=INK, font=NUM)
    b += shutter(220, 836)
    if auto:
        b += f'<circle cx="220" cy="836" r="46" fill="none" stroke="{INK}" stroke-width="2" stroke-dasharray="4 5"/>'
    b += f'<rect x="326" y="814" width="98" height="44" rx="22" fill="{INK}"/>' + T(375, 842, "完了", 17, "#000", 600, "middle", bg=INK)
    return b


# ============================================================
# システムの外観に従う画面（S-05〜S-08）
# ============================================================

def status_bar(p, time="21:14", fill=None):
    c = fill or p["LABEL"]
    bg = p["BG"]
    b = T(72, 38, time, 17, c, 600, "middle", bg=bg, font=NUM)
    # 電波・Wi-Fi・電池（満表示）
    for i in range(4):
        b += f'<rect x="{330 + i*5}" y="{36 - (i+1)*3}" width="3" height="{(i+1)*3}" rx="0.8" fill="{c}"/>'
    b += f'<path d="M354 28 a10 10 0 0 1 14 0 M357 31 a6 6 0 0 1 8 0" fill="none" stroke="{c}" stroke-width="1.8" stroke-linecap="round"/><circle cx="361" cy="34" r="1.6" fill="{c}"/>'
    b += f'<rect x="376" y="26" width="26" height="12" rx="3.5" fill="none" stroke="{c}" stroke-opacity="0.5"/><rect x="378" y="28" width="22" height="8" rx="2" fill="{c}"/>'
    return b


def glass_btn(cx, cy, icon, p, r=22, fill=None):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill or p["CHIP"]}"/>' + icon


def toggle(x, y, on, p):
    return (f'<rect x="{x}" y="{y}" width="63" height="28" rx="14" fill="{p["ON"] if on else p["OFFT"]}"/>'
            f'<circle cx="{x + (49 if on else 14)}" cy="{y+14}" r="12" fill="#FFFFFF"/>')


def viewer(mode, state=""):
    """S-06 ビューア。state: '' / text / empty"""
    p = PAL[mode]
    b = ""
    if state == "empty":
        b += status_bar(p)
        b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
        b += T(220, 90, "しずかカメラ", 17, p["LABEL"], 600, "middle", bg=p["PHOTO_BG"])
        b += ic_photo(220, 400, p["SUB"], 2.0)
        b += T(220, 470, "まだ写真はありません", 22, p["LABEL"], 700, "middle", bg=p["PHOTO_BG"])
        b += T(220, 502, "撮った写真とビデオはここに並びます。", 15, p["SUB"], 400, "middle", bg=p["PHOTO_BG"])
        b += T(220, 524, "写真アプリの「しずかカメラ」にも入ります。", 15, p["SUB"], 400, "middle", bg=p["PHOTO_BG"])
        b += f'<rect x="130" y="556" width="180" height="50" rx="25" fill="{p["ACC"]}"/>'
        b += T(220, 587, "カメラに戻る", 17, "#FFFFFF", 600, "middle", bg=p["ACC"])
        return b
    if state == "text":
        dsc, q = doc_scene(0, 150, 440, 587, "vt", quad=[(20, 170), (420, 170), (420, 717), (20, 717)])
        b += dsc
        # 選んだ行のハイライト（Live Text）
        b += f'<rect x="56" y="244" width="300" height="22" fill="#0A84FF" fill-opacity="0.35"/>'
        b += f'<rect x="56" y="274" width="300" height="22" fill="#0A84FF" fill-opacity="0.35"/>'
        b += f'<circle cx="56" cy="242" r="5" fill="#0A84FF"/><circle cx="356" cy="298" r="5" fill="#0A84FF"/>'
        # 編集メニュー（システム。選んだ範囲の下に出る）
        b += f'<rect x="96" y="312" width="248" height="42" rx="21" fill="{p["CELL"]}"/>'
        for i, t in enumerate(["コピー", "すべてを選択", "共有"]):
            x = [130, 214, 304][i]
            b += T(x, 339, t, 15, p["LABEL"], 500, "middle", bg=p["CELL"])
            if i:
                b += f'<line x1="{[0, 168, 270][i]}" y1="322" x2="{[0, 168, 270][i]}" y2="344" stroke="{p["SEP"]}"/>'
    else:
        b += scene(0, 150, 440, 587, "vw")
    b += status_bar(p)
    # 上のバー（Liquid Glass のボタン）：戻る・日時・形式
    b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
    b += T(220, 82, "12月10日", 15, p["LABEL"], 600, "middle", bg=p["PHOTO_BG"])
    b += T(220, 100, "21:14・HEIF 48MP" if state != "text" else "21:20・書類", 12, p["SUB"], 500, "middle", bg=p["PHOTO_BG"], font=NUM)
    # 写真の列（フィルムストリップ）
    for i in range(9):
        x = 4 + i * 48
        sel = i == 4
        fill = "#5E4A3C" if i % 3 else "#3A2F27"
        if state == "text" and sel:
            fill = "#E4DED3"
        b += f'<rect x="{x}" y="{772 if not sel else 766}" width="{44 if not sel else 44}" height="{44 if not sel else 56}" rx="4" fill="{fill}"/>'
    # 下のツールバー（共有・情報・文字・削除）
    y = 880
    b += f'<rect x="20" y="{y-26}" width="400" height="52" rx="26" fill="{p["CHIP"]}"/>'
    for i, ic in enumerate([ic_share, ic_info, ic_text, ic_trash]):
        x = 70 + i * 100
        col = p["ACC"] if (ic is ic_text and state == "text") else p["LABEL"]
        b += ic(x, y, col)
    return b


def pages_screen(mode, ax5=False):
    """S-05 書類のまとめ（PDF を作る前の確認）"""
    p = PAL[mode]
    b = status_bar(p)
    if ax5:
        # 最大の文字サイズ（AX5）：題名 Title 1 は 58pt、注記 Footnote は 44pt、ボタン Body は 53pt（hig-specs.md の値。
        # Title 1・Footnote の AX5 の値は Apple の Dynamic Type の表による）。ページは 1 列。バーの文字は大きくしない。
        b += glass_btn(40, 84, ic_xmark(40, 84, p["LABEL"]), p)
        b += T(220, 90, "書類 3 ページ", 17, p["LABEL"], 600, "middle", bg=p["BG"])
        b += f'<rect x="346" y="64" width="78" height="40" rx="20" fill="{p["CHIP"]}"/>' + T(385, 90, "編集", 17, p["LABEL"], 400, "middle", bg=p["CHIP"])
        b += T(24, 176, "2026-12-10", 58, p["LABEL"], 700, bg=p["BG"], font=NUM)
        b += T(24, 244, "の書類", 58, p["LABEL"], 700, bg=p["BG"])
        for k, ln in enumerate(["撮った順に", "並んでいます。", "「編集」で並べ", "替え・削除が", "できます。"]):
            b += T(24, 306 + k * 54, ln, 44, p["SUB"], 400, bg=p["BG"])
        # ページ（スクロールで続く。「写真アプリにも 3 枚を保存します」はページの下にあり、スクロールで見える）
        b += f'<rect x="90" y="560" width="260" height="346" rx="6" fill="#E4DED3" stroke="{p["SEP"]}"/>'
        for j in range(8):
            b += f'<rect x="114" y="{592 + j*24}" width="{100 if not j else 200 - (60 if j % 4 == 3 else 0)}" height="{6 if not j else 4}" rx="2" fill="{"#6E665C" if not j else "#A39B90"}"/>'
        b += f'<rect x="0" y="756" width="{W}" height="200" fill="{p["BG"]}"/>'
        b += f'<rect x="24" y="772" width="392" height="150" rx="40" fill="{p["ACC"]}"/>'
        b += T(220, 836, "PDF にして", 53, "#FFFFFF", 600, "middle", bg=p["ACC"])
        b += T(220, 898, "共有", 53, "#FFFFFF", 600, "middle", bg=p["ACC"])
        return b
    b += glass_btn(40, 84, ic_xmark(40, 84, p["LABEL"]), p)
    b += T(220, 90, "書類 3 ページ", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    b += f'<rect x="346" y="64" width="78" height="40" rx="20" fill="{p["CHIP"]}"/>' + T(385, 90, "編集", 17, p["LABEL"], 400, "middle", bg=p["CHIP"])
    b += T(24, 150, "2026-12-10 の書類", 28, p["LABEL"], 700, bg=p["BG"], font=NUM)
    b += T(24, 176, "撮った順に並んでいます。「編集」で並べ替え・削除ができます。", 13, p["SUB"], 400, bg=p["BG"])
    for i in range(3):
        cx = 24 + (i % 2) * 204
        cy = 200 + (i // 2) * 290
        b += f'<rect x="{cx}" y="{cy}" width="188" height="250" rx="6" fill="#E4DED3" stroke="{p["SEP"]}"/>'
        for j in range(10):
            lw = 140 - (40 if j % 4 == 3 else 0)
            b += f'<rect x="{cx+20}" y="{cy+28 + j*20}" width="{lw if j else 80}" height="{5 if not j else 3}" rx="1.5" fill="{"#6E665C" if not j else "#A39B90"}"/>'
        b += T(cx + 94, cy + 274, f"{i+1}", 13, p["SUB"], 600, "middle", bg=p["BG"], font=NUM)
    # 追加のページ（空き枠）
    cx, cy = 228, 490
    b += f'<rect x="{cx}" y="{cy}" width="188" height="250" rx="6" fill="none" stroke="{p["SUB"]}" stroke-dasharray="6 6"/>'
    b += T(cx + 94, cy + 132, "＋ ページを足す", 17, p["ACC"], 600, "middle", bg=p["BG"])
    # 下：PDF を作る（主な操作は 1 つ）
    b += f'<rect x="24" y="852" width="392" height="52" rx="26" fill="{p["ACC"]}"/>'
    b += T(220, 884, "PDF にして共有", 17, "#FFFFFF", 600, "middle", bg=p["ACC"])
    b += T(220, 832, "写真アプリにも 3 枚を保存します", 13, p["SUB"], 400, "middle", bg=p["BG"])
    return b


def sheet_pal(mode):
    """シートの色。ダークでは手前の面（高階調）の色にする。"""
    p = PAL[mode]
    if mode == "dark":
        p = dict(p, BG="#1C1C1E", CELL="#2C2C2E", SEP="#48484A", OFFT="#48484A", CHIP="#3A3A3C")
    return p


def settings(mode, ax5=False, look=False):
    """S-07 設定（カメラから開くシート。閉じるボタンだけ。変えた設定はすぐに効く）
    look：F19 の「写り」の行を足した形（F19 が決まるまで、もとの S-07 は変えない）"""
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_xmark(40, 84, p["LABEL"]), p)
    b += T(220, 90, "設定", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    if ax5:
        # 最大の文字サイズ（AX5、Body 53pt）。行は縦に積み、値は次の行へ。バーの文字は大きくしない。
        y = 160
        rows = [("写真の解像度", "48MP"), ("数値を表示", None, False), ("グリッド", None, True)]
        b += T(24, y, "撮影", 13, p["SUB"], 600, bg=p["BG"])
        b += f'<rect x="16" y="{y+12}" width="408" height="712" rx="14" fill="{p["CELL"]}"/>'
        yy = y + 80
        b += T(32, yy, "写真の", 53, p["LABEL"], 400, bg=p["CELL"])
        b += T(32, yy + 64, "解像度", 53, p["LABEL"], 400, bg=p["CELL"])
        b += T(32, yy + 128, "48MP", 53, p["SUB"], 400, bg=p["CELL"], font=NUM)
        b += (f'<path d="M190 {yy+96} l9 -9 l9 9 M190 {yy+112} l9 9 l9 -9" fill="none" stroke="{p["SUB"]}" '
              f'stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
        b += f'<line x1="32" y1="{yy+160}" x2="424" y2="{yy+160}" stroke="{p["SEP"]}"/>'
        yy += 230
        # LUT の行（標準の S-07 と同じ位置）。名前を大きく、「7 個」と chevron は次の行へ
        b += T(32, yy, "LUT", 53, p["LABEL"], 400, bg=p["CELL"])
        b += T(32, yy + 64, "7 個", 53, p["SUB"], 400, bg=p["CELL"])
        b += (f'<path d="M150 {yy+30} l12 12 l-12 12" fill="none" stroke="{p["SUB"]}" '
              f'stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
        b += f'<line x1="32" y1="{yy+96}" x2="424" y2="{yy+96}" stroke="{p["SEP"]}"/>'
        yy += 166
        if look:   # F19・F20：「写り」の行（LUT と同じ組み方。「16 種類」と chevron は次の行）。グリッド以降はスクロールの先
            b += T(32, yy, "写り", 53, p["LABEL"], 400, bg=p["CELL"])
            b += T(32, yy + 64, "16 種類", 53, p["SUB"], 400, bg=p["CELL"])
            b += (f'<path d="M244 {yy+30} l12 12 l-12 12" fill="none" stroke="{p["SUB"]}" '
                  f'stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
            b += f'<line x1="32" y1="{yy+96}" x2="424" y2="{yy+96}" stroke="{p["SEP"]}"/>'
            yy += 166
            b += T(32, yy, "数値を表示", 53, p["LABEL"], 400, bg=p["CELL"])
            b += toggle(32, yy + 30, False, p)
            b += T(24, 900, "（下へスクロールすると続きの項目）", 13, p["SUB"], 400, bg=p["BG"])
            return b
        b += T(32, yy, "数値を表示", 53, p["LABEL"], 400, bg=p["CELL"])
        b += toggle(32, yy + 30, False, p)
        b += f'<line x1="32" y1="{yy+84}" x2="424" y2="{yy+84}" stroke="{p["SEP"]}"/>'
        yy += 154
        b += T(32, yy, "グリッド", 53, p["LABEL"], 400, bg=p["CELL"])
        b += toggle(32, yy + 30, True, p)
        # 水準器以降はスクロールで続く
        b += T(24, 900, "（下へスクロールすると続きの項目）", 13, p["SUB"], 400, bg=p["BG"])
        return b
    groups = [
        ("撮影", [("写真の解像度", "48MP", "menu"), ("LUT", "7 個", "chev"), ("数値を表示", False, "tog"), ("グリッド", True, "tog"), ("水準器", True, "tog")],
         ["数値の帯には ISO・シャッター速度・ホワイトバランス・", "残り枚数・水平の角度を出します。"]),
        ("撮れたときの合図", [("振動", True, "tog"), ("画面を一瞬暗くする", True, "tog")],
         ["音は鳴らしません。どちらも切ると、撮れたことは", "サムネイルが変わることだけで分かります。"]),
        ("保存", [("撮影場所を記録", False, "tog"), ("保存先", "しずかカメラ", "val")],
         ["オンにすると、位置情報の使用を許可するかを尋ねます。"]),
        ("このアプリについて", [("使うときの注意", "", "chev"), ("バージョン", "1.0", "val")], None),
    ]
    if look:
        groups[0][1].insert(2, ("写り", "16 種類", "chev"))  # 本体 5・年代 6・レンズ 5（F20 承認後）
    y = 128
    for title, rows, foot in groups:
        if look and y > 860:   # 「写り」の行を足した分、最後のグループはスクロールの先（切れた文字を描かない）
            break
        b += T(32, y + 18, title, 13, p["SUB"], 600, bg=p["BG"])
        y += 28
        b += f'<rect x="16" y="{y}" width="408" height="{len(rows)*52}" rx="14" fill="{p["CELL"]}"/>'
        for i, (lab, val, kind) in enumerate(rows):
            ry = y + i * 52
            if i:
                b += f'<line x1="32" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
            b += T(32, ry + 32, lab, 17, p["LABEL"], 400, bg=p["CELL"])
            if kind == "tog":
                b += toggle(345, ry + 12, val, p)
            elif kind == "menu":  # プルダウン（値と上下の矢印 chevron.up.chevron.down）
                b += T(382, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
                b += (f'<path d="M392 {ry+22} l5 -5 l5 5 M392 {ry+30} l5 5 l5 -5" fill="none" stroke="{p["SUB"]}" '
                      f'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>')
            elif kind == "chev":
                if val:
                    b += T(388, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
                b += f'<path d="M400 {ry+20} l6 6 l-6 6" fill="none" stroke="{p["SUB"]}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
            else:
                b += T(404, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
        y += len(rows) * 52
        if foot:
            for k, ln in enumerate(foot):
                b += T(32, y + 22 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
            y += 12 + 18 * len(foot)
        y += 14
    return b


def lut_list(mode):
    """S-09 LUT の管理（設定のシートの中で進む画面）。内蔵の LUT と読み込んだ LUT。"""
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
    b += T(220, 90, "LUT", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    b += f'<rect x="346" y="64" width="78" height="40" rx="20" fill="{p["CHIP"]}"/>' + T(385, 90, "編集", 17, p["LABEL"], 400, "middle", bg=p["CHIP"])
    groups = [("内蔵", LUTS_BUILTIN),
              ("読み込んだ LUT", [("夕方テスト", "33 × 33 × 33・.cube", "#5A4E6E")])]
    y = 128
    for title, rows in groups:
        b += T(32, y + 18, title, 13, p["SUB"], 600, bg=p["BG"])
        y += 28
        b += f'<rect x="16" y="{y}" width="408" height="{len(rows)*64}" rx="14" fill="{p["CELL"]}"/>'
        for i, (n, sub, col) in enumerate(rows):
            ry = y + i * 64
            if i:
                b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
            b += f'<rect x="32" y="{ry+14}" width="36" height="36" rx="8" fill="{col}"/>'
            b += T(84, ry + 29, n, 17, p["LABEL"], 400, bg=p["CELL"])
            b += T(84, ry + 50, sub, 13, p["SUB"], 400, bg=p["CELL"], font=NUM)
        y += len(rows) * 64 + 14
    b += f'<rect x="16" y="{y+8}" width="408" height="52" rx="14" fill="{p["CELL"]}"/>'
    b += T(32, y + 41, "ファイルから読み込む…", 17, "#0062CC" if mode == "light" else "#409CFF", 400, bg=p["CELL"])
    for k, ln in enumerate(["読み込めるのは .cube 形式の 3D LUT です。", "LUT はこの端末の中だけに保存します。",
                            "写真とビデオ（SDR）に当てて保存します。", "ProRAW のあいだは使えません。"]):
        b += T(32, y + 84 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
    return b


def look_list(mode):
    """S-10 写りの一覧（設定のシートの中で進む画面。F19）。内蔵だけなので、見るだけ（読み込み・削除はない）。"""
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
    b += T(220, 90, "写り", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    y = 116
    for title, rows in (("本体（色・明暗・粒・輪郭）", BODIES), ("レンズ（ボケ・四隅の暗さ・ゆがみ・にじみ）", LENSES)):
        b += T(32, y + 18, title, 13, p["SUB"], 600, bg=p["BG"])
        y += 28
        b += f'<rect x="16" y="{y}" width="408" height="{len(rows)*60}" rx="14" fill="{p["CELL"]}"/>'
        for i, (n, sub, key) in enumerate(rows):
            ry = y + i * 60
            if i:
                b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
            if key.startswith("#"):
                b += f'<rect x="32" y="{ry+12}" width="36" height="36" rx="8" fill="{key}"/>'
            else:
                b += lens_swatch(32, ry + 12, key, f"s10{mode}{i}", s=36, r=8)
            b += T(84, ry + 27, n, 17, p["LABEL"], 400, bg=p["CELL"])
            b += T(84, ry + 47, sub, 13, p["SUB"], 400, bg=p["CELL"])
        y += len(rows) * 60 + 12
    for k, ln in enumerate(["特徴をまねた疑似の効果です。実際のカメラやレンズと", "同じ写りにはなりません。選ぶのはカメラ画面の「写り」です。",
                            "背景のボケはポートレートのときだけ付きます。",
                            "ProRAW・スロー・4K 120・ProRes・Apple Log・",
                            "空間ビデオ・書類では使えません。"]):
        b += T(32, y + 14 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
    return b


def onboarding(mode, ax5=False):
    """S-08 初回案内（1 画面）。「続ける」でカメラの許可を尋ねる（マイク・写真は初めて使うときに尋ねる）。"""
    p = PAL[mode]
    bg = p["BG"] if mode == "dark" else "#FFFFFF"
    b = f'<rect width="{W}" height="{H}" fill="{bg}"/>' + status_bar(dict(p, BG=bg))
    if ax5:
        b += T(24, 130, "しずかカメラ", 60, p["LABEL"], 700, bg=bg)
        y = 220
        for icon, line1, rest in [(ic_silent, "シャッター", ["音を鳴らさずに", "撮ります"]),
                                  (ic_shield, "人の迷惑に", ["なる撮影は", "しないで", "ください"])]:
            b += T(24, y, line1, 53, p["LABEL"], 600, bg=bg)
            for k, r in enumerate(rest):
                b += T(24, y + 64 * (k + 1), r, 53, p["LABEL"], 600, bg=bg)
            y += 64 * (len(rest) + 1) + 24
        b += f'<rect x="0" y="800" width="{W}" height="156" fill="{bg}"/>'
        b += f'<rect x="24" y="812" width="392" height="88" rx="44" fill="{p["ACC"]}"/>'
        b += T(220, 870, "続ける", 53, "#FFFFFF", 600, "middle", bg=p["ACC"])
        b += T(220, 790, "（続きはスクロール）", 13, p["SUB"], 400, "middle", bg=bg)
        return b
    b += T(220, 170, "しずかカメラ", 34, p["LABEL"], 700, "middle", bg=bg)
    b += T(220, 202, "音を鳴らさずに撮るカメラです", 17, p["SUB"], 400, "middle", bg=bg)
    items = [
        (lambda x, y: ic_silent(x - 11, y - 9, p["LABEL"]), "シャッター音が鳴りません",
         ["写真もビデオも、撮れたことは振動と", "画面を一瞬暗くしてお知らせします。"]),
        (lambda x, y: ic_lockphone(x, y, p["LABEL"]), "写真は端末の中だけ",
         ["アカウント登録も通信もありません。", "写真アプリの「しずかカメラ」に入ります。"]),
        (lambda x, y: ic_shield(x, y, p["LABEL"]), "人の迷惑になる撮影はしない",
         ["人を無断で撮ること、撮影が禁止された", "場所で使うことはやめてください。"]),
    ]
    y = 290
    for draw, head, lines in items:
        b += draw(48, y)
        b += T(84, y + 6, head, 17, p["LABEL"], 600, bg=bg)
        for k, ln in enumerate(lines):
            b += T(84, y + 32 + k * 22, ln, 15, p["SUB"], 400, bg=bg)
        y += 130
    b += T(220, 784, "次にカメラの使用の許可を尋ねます。", 13, p["SUB"], 400, "middle", bg=bg)
    b += T(220, 804, "マイクと写真は、初めて使うときに尋ねます。", 13, p["SUB"], 400, "middle", bg=bg)
    b += f'<rect x="24" y="828" width="392" height="52" rx="26" fill="{p["ACC"]}"/>'
    b += T(220, 860, "続ける", 17, "#FFFFFF", 600, "middle", bg=p["ACC"])
    return b


# ============================================================
# iPhone Duo（外側の縦、内側の横：開いた・半分折った）と iPad
# 位置は近似（Apple は pt 寸法・カメラ位置を公開していない。hig-specs.md 1-2）
# ============================================================

def side_column(x, top, bottom, mode_sel="写真", vertical_modes=True, bg=GROUND, flip=True):
    """横に置く操作の列（後端）。上から 設定・ライト・タイマー → モード → シャッター → 写真。"""
    cx = x
    b = round_btn(cx, top, ic_gear(cx, top)) + round_btn(cx, top + 50, ic_torch(cx, top + 50)) + round_btn(cx, top + 100, ic_timer(cx, top + 99))
    mid = (top + bottom) / 2 + 20
    if vertical_modes:
        ms = ["ポートレート", "写真", "ビデオ"]
        for i, m in enumerate(ms):
            on = m == mode_sel
            b += T(cx, mid - 110 + i * 30, m, 13 if len(m) > 3 else 15, INK if on else DIM, 700 if on else 500, "middle", bg=bg)
    b += shutter(cx, mid, r=36)
    if flip:
        b += round_btn(cx, mid + 76, ic_flip(cx, mid + 76), r=22)
    b += thumb(cx - 22, bottom - 44, s=44, uid=f"sc{x}")
    return b


def duo_outer(look=False):
    w, h = 466, 678
    # プレビュー 4:3（縦）380×507、左寄せ。右の列（後端）に操作。右上の角はカメラ（近似）。
    b = scene(0, 60, 380, 507, "do") + grid(0, 60, 380, 507) + ic_level(190, 314)
    b += ic_silent(16, 22) + T(44, 37, "無音", 15, INK, 600)
    b += chip(160, 31, "HEIF 48MP") + chip(250, 31, "4:3", w=56)
    b += zoom_pill(190, 530, ["0.5", "1", "2"], "1") + lut_chip(530, x=16)
    b += T(190, 610, "書類　ポートレート", 15, DIM, 500, "end", bg=GROUND)
    b += T(222, 610, "写真", 15, INK, 700, "middle") + f'<circle cx="222" cy="622" r="2.5" fill="{INK}"/>'
    b += T(254, 610, "ビデオ　スロー", 15, DIM, 500, bg=GROUND)
    # 後端の列
    b += f'<rect x="{w-58}" y="10" width="44" height="44" rx="22" fill="#000" stroke="{FAINT}" stroke-dasharray="3 3"/>'  # 前面カメラ（近似）
    cx = 423
    b += round_btn(cx, 92, ic_gear(cx, 92)) + round_btn(cx, 142, ic_torch(cx, 142)) + round_btn(cx, 192, ic_timer(cx, 191))
    b += shutter(cx, 330, r=36)
    b += round_btn(cx, 420, ic_flip(cx, 420), r=22)
    b += thumb(cx - 22, 560, s=44, uid="duo")
    if look:   # F19：「写り」は LUT と対にしてプレビューの右下（縦の列とは重ねない）
        b += look_chip(530, on=True, xr=364)
    return doc(w, h, GROUND, b, "iPhone Duo 外側 S-01" + (" 写り" if look else ""), home=True)


def duo_inner_portrait(folded=False, look=False):
    """内側・縦向き（669×951）。半分折ると折り目は横一文字（y 475.5）。上に見る内容、下に操作。"""
    w, h = 669, 951
    b = ic_silent(22, 26) + T(50, 41, "無音", 15, INK, 600)
    b += chip(102 + 53.5, 35, "HEIF 48MP") + chip(102 + 107 + 8 + 28, 35, "4:3", w=56)
    b += round_btn(525, 35, ic_timer(525, 34)) + round_btn(577, 35, ic_torch(577, 35)) + round_btn(629, 35, ic_gear(629, 35))
    if not folded:
        b += scene(64.5, 70, 540, 720, "dip") + grid(64.5, 70, 540, 720) + ic_level(334.5, 430)
        b += zoom_pill(334.5, 750, ["0.5", "1", "2"], "1") + lut_chip(750, x=80)
        b += mode_row(824, "写真", cx=334.5, width=669)
        b += thumb(80, 862, uid="dip") + shutter(334.5, 886) + round_btn(589, 886, ic_flip(589, 886), r=24)
        if look:
            b += look_chip(750, on=True, xr=588.5)
        return doc(w, h, GROUND, b, "iPhone Duo 内側 縦 S-01" + (" 写り" if look else ""), home=True)
    b += scene(192, 72, 285, 380, "dipf") + grid(192, 72, 285, 380) + ic_level(334.5, 262)
    b += f'<line x1="0" y1="475.5" x2="{w}" y2="475.5" stroke="{FAINT}" stroke-dasharray="4 6"/>'  # 折り目（説明用の線）
    b += zoom_pill(334.5, 540, ["0.5", "1", "2"], "1") + lut_chip(540, x=150)
    b += mode_row(616, "写真", cx=334.5, width=669)
    b += thumb(96, 712, s=48, uid="dipf") + shutter(334.5, 736, r=44) + round_btn(573, 736, ic_flip(573, 736), r=24)
    if look:   # 半分折り：倍率と同じ行（折り目の下の半分）の右。LUT と左右対称
        b += look_chip(540, on=True, xr=519)
    return doc(w, h, GROUND, b, "iPhone Duo 内側 縦 半分折り S-01" + (" 写り" if look else ""), home=True)


def duo_inner(folded=False, look=False):
    w, h = 951, 669
    if not folded:
        # 完全に開いた：プレビュー 4:3（横）832×624、右の列（後端）に操作
        b = scene(10, 22, 832, 624, "di") + grid(10, 22, 832, 624) + ic_level(426, 334, 90)
        b += f'<rect x="22" y="31" width="96" height="34" rx="17" fill="{PILL}"/>'
        b += ic_silent(34, 39) + T(62, 54, "無音", 15, INK, 600, bg=PILL)
        b += chip(396, 48, "HEIF 48MP") + chip(486, 48, "4:3", w=56)
        b += zoom_pill(426, 600, ["0.5", "1", "2"], "1") + lut_chip(600, x=26)
        b += side_column(898, 60, 640)
        if look:
            b += look_chip(600, on=True, xr=826)
        return doc(w, h, GROUND, b, "iPhone Duo 内側 横 S-01" + (" 写り" if look else ""), home=False)
    # 半分折った：中央（x 475.5 ±13）に何も置かない。左はプレビュー、右は操作。
    b = scene(14, 162, 448, 336, "dif") + grid(14, 162, 448, 336) + ic_level(238, 330)
    b += ic_silent(24, 117) + T(52, 132, "無音", 15, INK, 600)
    b += chip(300, 126, "HEIF 48MP") + chip(394, 126, "4:3", w=56)
    b += zoom_pill(238, 560, ["0.5", "1", "2"], "1") + lut_chip(560, x=30)
    b += f'<line x1="475.5" y1="0" x2="475.5" y2="{h}" stroke="{FAINT}" stroke-dasharray="4 6"/>'  # 折り目（説明用の線）
    rx = 489
    b += round_btn(rx + 40, 60, ic_gear(rx + 40, 60)) + round_btn(rx + 90, 60, ic_torch(rx + 90, 60)) + round_btn(rx + 140, 60, ic_timer(rx + 140, 59))
    b += mode_row(330, "写真", cx=rx + 230, width=w) if False else (
        T(rx + 120, 330, "ポートレート", 15, DIM, 500, "middle") + T(rx + 230, 330, "写真", 15, INK, 700, "middle")
        + T(rx + 320, 330, "ビデオ", 15, DIM, 500, "middle") + f'<circle cx="{rx+230}" cy="342" r="2.5" fill="{INK}"/>')
    b += thumb(rx + 60, 456, s=48, uid="dfo") + shutter(rx + 230, 480, r=44) + round_btn(rx + 400, 480, ic_flip(rx + 400, 480), r=24)
    if look:   # 半分折り：倍率と同じ行の右（プレビューのある左半分の中。折り目にかけない）
        b += look_chip(560, on=True, xr=446)
    return doc(w, h, GROUND, b, "iPhone Duo 内側 横 半分折り S-01" + (" 写り" if look else ""), home=False)


def ipad_landscape(look=False):
    w, h = 1376, 1032
    b = scene(0, 0, w, h, "ip") + grid(0, 0, w, h) + ic_level(688, 516, 120)
    b += f'<rect x="1250" y="24" width="112" height="{h-48}" rx="56" fill="{PILL}"/>'
    b += f'<rect x="20" y="29" width="96" height="34" rx="17" fill="{PILL}"/>'
    b += ic_silent(32, 37) + T(60, 52, "無音", 15, INK, 600, bg=PILL) + chip(588, 46, "HEIF 48MP", fill=PILL) + chip(678, 46, "4:3", fill=PILL, w=56)
    b += zoom_pill(618, 980, ["0.5", "1", "2"], "1") + lut_chip(980, x=20)
    cx = 1306
    b += round_btn(cx, 60, ic_gear(cx, 60)) + round_btn(cx, 110, ic_torch(cx, 110)) + round_btn(cx, 160, ic_timer(cx, 159))
    for i, m in enumerate(["書類", "ポートレート", "写真", "ビデオ", "スロー"]):
        on = m == "写真"
        b += T(cx, 390 + i * 34, m, 13 if len(m) > 3 else 15, INK if on else DIM, 700 if on else 500, "middle", bg=PILL)
    b += shutter(cx, 620, r=40)
    b += round_btn(cx, 730, ic_flip(cx, 730), r=24)
    b += thumb(cx - 24, 930, s=48, uid="ipl")
    if look:
        b += look_chip(980, on=True, xr=1234)
    return doc(w, h, GROUND, b, "iPad 横 S-01" + (" 写り" if look else ""), home=False)


def ipad_narrow(look=False):
    w, h = 600, 1032
    b = scene(0, 80, 600, 800, "ipn") + grid(0, 80, 600, 800) + ic_level(300, 480)
    b += ic_silent(22, 33) + T(50, 48, "無音", 15, INK, 600)
    b += chip(250, 42, "HEIF 48MP") + chip(340, 42, "4:3", w=56)
    b += round_btn(560, 42, ic_gear(560, 42)) + round_btn(508, 42, ic_torch(508, 42)) + round_btn(456, 42, ic_timer(456, 41))
    b += zoom_pill(300, 840, ["0.5", "1", "2"], "1") + lut_chip(840, x=16)
    b += mode_row(912, "写真", cx=300, width=600, modes=["書類", "ポートレート", "写真", "ビデオ", "スロー"])
    b += thumb(60, 942, uid="ipn") + shutter(300, 966, r=34) + round_btn(540, 966, ic_flip(540, 966), r=22)
    if look:
        b += look_chip(840, on=True, xr=584)
    return doc(w, h, GROUND, b, "iPad 細いウィンドウ S-01" + (" 写り" if look else ""), home=True)


# ============================================================
# 書き出し
# ============================================================

def write(name, svg_text):
    (OUT / name).write_text(svg_text, encoding="utf-8")


def cam(name, body):
    """暗い画面：light と dark に同じ内容を書く。"""
    write(f"iphone-large-{name}.svg", doc(W, H, GROUND, body, name, island=ISLAND))


def sys_screen(name, fn, **kw):
    for m in ("light", "dark"):
        p = PAL[m]
        bg = p["PHOTO_BG"] if name.startswith("S-06") else sheet_pal(m)["BG"] if name.startswith(("S-07", "S-09", "S-10")) else p["BG"]
        write(f"iphone-large-{name}-{m}.svg", doc(W, H, bg, fn(m, **kw), name, island=ISLAND, home_fill=p["LABEL"]))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("*.svg"):
        f.unlink()
    for st in ["", "r45", "r11", "r169", "lut", "luton", "hud", "hud24", "portrait", "lock", "qr", "timer", "burst", "empty", "ax5", "noperm"]:
        cam("S-01" + (f"-{st}" if st else ""), camera_photo(st))
    for st in ["", "hud", "rec", "rec-hud", "warn", "slow", "spatial", "luton", "dual", "dual-rec"]:
        cam("S-02" + (f"-{st}" if st else ""), camera_video(st))
    cam("S-03-photo", format_sheet("photo"))
    cam("S-03-video", format_sheet("video"))
    cam("S-03-mic", mic_sheet())
    cam("S-04", camera_document("auto"))
    cam("S-04-manual", camera_document("manual"))
    sys_screen("S-05", pages_screen)
    sys_screen("S-05-ax5", pages_screen, ax5=True)
    sys_screen("S-06", viewer)
    sys_screen("S-06-text", viewer, state="text")
    sys_screen("S-06-empty", viewer, state="empty")
    sys_screen("S-07", settings)
    sys_screen("S-07-ax5", settings, ax5=True)
    sys_screen("S-08", onboarding)
    sys_screen("S-09", lut_list)
    sys_screen("S-08-ax5", onboarding, ax5=True)
    # F19 写り（カメラ本体とレンズの写り・疑似）。F19 が決まるまで、もとのモックには「写り」のボタンを足さない
    for st in ["look", "look-lens", "lookon", "look-raw", "portrait-look"]:
        cam(f"S-01-{st}", camera_photo(st))
    for st in ["lookon", "dual-look", "look-limit"]:
        cam(f"S-02-{st}", camera_video(st))
    sys_screen("S-07-look", settings, look=True)
    sys_screen("S-07-look-ax5", settings, ax5=True, look=True)
    sys_screen("S-10", look_list)
    write("iphone-duo-outer-S-01-look.svg", duo_outer(look=True))
    write("iphone-duo-inner-landscape-S-01-look.svg", duo_inner(look=True))
    write("iphone-duo-inner-landscape-S-01-folded-look.svg", duo_inner(True, look=True))
    write("iphone-duo-inner-S-01-look.svg", duo_inner_portrait(look=True))
    write("iphone-duo-inner-S-01-folded-look.svg", duo_inner_portrait(True, look=True))
    write("ipad-landscape-S-01-look.svg", ipad_landscape(look=True))
    write("ipad-narrow-S-01-look.svg", ipad_narrow(look=True))
    # F20 年代の写り（2026-12-11 承認済み）。もとのモック（S-01-look・S-10 など）は変えない
    for st in ["era", "era-heisei", "era-heisei-on"]:
        cam(f"S-01-{st}", camera_era(st))
    sys_screen("S-10-era", era_list)
    write("iphone-duo-outer-S-01.svg", duo_outer())
    write("iphone-duo-inner-landscape-S-01.svg", duo_inner())
    write("iphone-duo-inner-S-01.svg", duo_inner_portrait())
    write("iphone-duo-inner-S-01-folded.svg", duo_inner_portrait(True))
    write("iphone-duo-inner-landscape-S-01-folded.svg", duo_inner(True))
    write("ipad-landscape-S-01.svg", ipad_landscape())
    write("ipad-narrow-S-01.svg", ipad_narrow())
    print("built", len(list(OUT.glob("*.svg"))))

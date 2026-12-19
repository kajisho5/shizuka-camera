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


def mode_row(cy, sel, cx=220, bg=GROUND, width=440, size=15, modes=None, left=24):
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
        if x - w / 2 < left or x + w / 2 > width - 24:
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
        b += pk + look_chip(zy, on=True)
    else:
        b += zoom_pill(220, zy, zooms, "1") + look_chip(zy, on=True)
    b += pro_toggle(16, PY + 30, False, w=54)   # おまかせ（LUT は出さない）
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
    if looks:
        b += look_fx(0, PY, 440, PH, "p")
    if state not in ("portrait", "portrait-look", "qr", "lock", "look", "look-lens"):
        b += grid(cx0, cy0, cw, ch)
    if state not in ("qr", "look", "look-lens"):
        b += ic_level(220, 405)
    b += top_row(fmt, timer_on=(state == "timer"), ratio=None if state == "look-raw" else ratio)
    hud = state in ("hud", "hud24")
    # おまかせ：プレビューの左上に「プロ」の切り替え（LUT は出さない。2026-12-11 決定）。ポートレートでは出さない
    lx = max(16, cx0 + 8)   # 切り抜く枠の内側に置く
    if state not in ("portrait", "portrait-look"):
        b += pro_toggle(lx, cy0 + (23 if hud else 30), False, w=54)
    if hud:   # 数値の帯（見るだけ）は「プロ」の右に並べる
        b += hud_top(PY, [("ISO", "125"), ("SS", "1/60"), ("WB", "4200K"), ("EV", "±0.0")], x0=78)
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
    lxr = min(424, cx0 + cw - 8)
    if state in ("look", "look-lens"):
        # 「写り」の帯はボタンの行の上に出す。倍率は隠し、写りのボタンは残す
        if state == "look":
            b += look_picker(zy - 38 - LOOK_H, "本体")
        else:
            b += look_picker(zy - 38 - LOOK_H, "レンズ", note="倍率を 2 倍に。背景のボケはポートレートで")
        b += look_chip(zy, on=True)
    else:
        b += zoom_pill(cx0 + cw / 2, zy, zooms, zsel)
        if state != "look-raw":   # ProRAW のあいだは写りを出さない
            b += look_chip(zy, on=state in ("lookon", "portrait-look"), xr=lxr)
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
    pro_ok = not rec and not dual and state != "spatial"   # プロはビデオ・スローだけ（前後同時・空間ビデオ・録画中は出さない）
    if hud:
        b += hud_top(VY if not state == "warn" else 160, [("ISO", "200"), ("SS", "1/120"), ("WB", "4200K"), ("記録", "HEVC")],
                     x0=78 if pro_ok else 16)
    if state == "warn":
        b += f'<rect x="16" y="114" width="408" height="44" rx="22" fill="{WARN_BG}"/>'
        b += ic_warn(34, 128) + T(60, 142, "空き容量が少なくなっています　残り約 14 分", 15, WARN, 600, bg=WARN_BG)
    if state == "spatial":
        b += chip(220, 150, "2 つのカメラで記録します", fill=PILL, size=13, w=196)
    zy = 680 if hud else 700
    if state == "lookon":
        b += look_fx(0, VY, 440, 782, "v")
    if pro_ok:   # 写りの膜より手前に描く
        b += pro_toggle(16, VY + (23 if hud else 30), False, w=54)
    vz = ["0.5", "1", "2", "4"] if state not in ("spatial", "slow") else (["1"] if state == "spatial" else ["0.5", "1"])
    if dual:
        vz = ["0.5", "1", "2"]   # 後ろのカメラだけ倍率を変える。選べる倍率は実機で確かめてから決める（F16）
    # LUT はプロのときだけ（2026-12-11 決定）。おまかせのビデオには出さない（プロの形は S-02-luton・S-02-pro-a）
    if state == "dual-look":   # 帯を開いているあいだ倍率は隠す（LUT の帯と同じ）
        b += look_picker(zy - 38 - LOOK_H, "レンズ", lens_off=True,
                         note="同時撮影のあいだ、レンズの写りは使えません。") + look_chip(zy, on=True)
    elif state == "look-limit":   # 録画の前に決まる：その解像度・fps で間に合わない見本は薄くし、理由を文で出す
        b += look_picker(zy - 38 - LOOK_H, "レンズ", lens_off=True, uid="lim",
                         note="4K 60 では使えません（4K 30 まで）。") + look_chip(zy, on=True)
    else:
        b += zoom_pill(220, zy, vz, "1")
    if not rec and state not in ("slow", "spatial", "dual-look", "look-limit"):   # 写りはスロー・空間ビデオ・録画中は出さない
        b += look_chip(zy, on=state == "lookon")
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
    b += zoom_pill(190, 530, ["0.5", "1", "2"], "1") + pro_toggle(16, 90, False, w=54)   # おまかせ：LUT は出さない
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
    b += look_chip(530, on=look, xr=364)   # F19：「写り」はプレビューの右下（縦の列とは重ねない）
    return doc(w, h, GROUND, b, "iPhone Duo 外側 S-01" + (" 写り" if look else ""), home=True)


def duo_inner_portrait(folded=False, look=False):
    """内側・縦向き（669×951）。半分折ると折り目は横一文字（y 475.5）。上に見る内容、下に操作。"""
    w, h = 669, 951
    b = ic_silent(22, 26) + T(50, 41, "無音", 15, INK, 600)
    b += chip(102 + 53.5, 35, "HEIF 48MP") + chip(102 + 107 + 8 + 28, 35, "4:3", w=56)
    b += round_btn(525, 35, ic_timer(525, 34)) + round_btn(577, 35, ic_torch(577, 35)) + round_btn(629, 35, ic_gear(629, 35))
    if not folded:
        b += scene(64.5, 70, 540, 720, "dip") + grid(64.5, 70, 540, 720) + ic_level(334.5, 430)
        b += zoom_pill(334.5, 750, ["0.5", "1", "2"], "1") + pro_toggle(80.5, 100, False, w=54)
        b += mode_row(824, "写真", cx=334.5, width=669)
        b += thumb(80, 862, uid="dip") + shutter(334.5, 886) + round_btn(589, 886, ic_flip(589, 886), r=24)
        b += look_chip(750, on=look, xr=588.5)
        return doc(w, h, GROUND, b, "iPhone Duo 内側 縦 S-01" + (" 写り" if look else ""), home=True)
    b += scene(192, 72, 285, 380, "dipf") + grid(192, 72, 285, 380) + ic_level(334.5, 262)
    b += f'<line x1="0" y1="475.5" x2="{w}" y2="475.5" stroke="{FAINT}" stroke-dasharray="4 6"/>'  # 折り目（説明用の線）
    b += zoom_pill(334.5, 540, ["0.5", "1", "2"], "1") + pro_toggle(200, 102, False, w=54)
    b += mode_row(616, "写真", cx=334.5, width=669)
    b += thumb(96, 712, s=48, uid="dipf") + shutter(334.5, 736, r=44) + round_btn(573, 736, ic_flip(573, 736), r=24)
    b += look_chip(540, on=look, xr=519)   # 半分折り：倍率と同じ行（折り目の下の半分）の右
    return doc(w, h, GROUND, b, "iPhone Duo 内側 縦 半分折り S-01" + (" 写り" if look else ""), home=True)


def duo_inner(folded=False, look=False):
    w, h = 951, 669
    if not folded:
        # 完全に開いた：プレビュー 4:3（横）832×624、右の列（後端）に操作
        b = scene(10, 22, 832, 624, "di") + grid(10, 22, 832, 624) + ic_level(426, 334, 90)
        b += f'<rect x="22" y="31" width="96" height="34" rx="17" fill="{PILL}"/>'
        b += ic_silent(34, 39) + T(62, 54, "無音", 15, INK, 600, bg=PILL)
        b += chip(396, 48, "HEIF 48MP") + chip(486, 48, "4:3", w=56)
        b += zoom_pill(426, 600, ["0.5", "1", "2"], "1") + pro_toggle(22, 102, False, w=54)
        b += side_column(898, 60, 640)
        b += look_chip(600, on=look, xr=826)
        return doc(w, h, GROUND, b, "iPhone Duo 内側 横 S-01" + (" 写り" if look else ""), home=False)
    # 半分折った：中央（x 475.5 ±13）に何も置かない。左はプレビュー、右は操作。
    b = scene(14, 162, 448, 336, "dif") + grid(14, 162, 448, 336) + ic_level(238, 330)
    b += ic_silent(24, 117) + T(52, 132, "無音", 15, INK, 600)
    b += chip(300, 126, "HEIF 48MP") + chip(394, 126, "4:3", w=56)
    b += zoom_pill(238, 560, ["0.5", "1", "2"], "1") + pro_toggle(28, 192, False, w=54)
    b += f'<line x1="475.5" y1="0" x2="475.5" y2="{h}" stroke="{FAINT}" stroke-dasharray="4 6"/>'  # 折り目（説明用の線）
    rx = 489
    b += round_btn(rx + 40, 60, ic_gear(rx + 40, 60)) + round_btn(rx + 90, 60, ic_torch(rx + 90, 60)) + round_btn(rx + 140, 60, ic_timer(rx + 140, 59))
    b += mode_row(330, "写真", cx=rx + 230, width=w) if False else (
        T(rx + 120, 330, "ポートレート", 15, DIM, 500, "middle") + T(rx + 230, 330, "写真", 15, INK, 700, "middle")
        + T(rx + 320, 330, "ビデオ", 15, DIM, 500, "middle") + f'<circle cx="{rx+230}" cy="342" r="2.5" fill="{INK}"/>')
    b += thumb(rx + 60, 456, s=48, uid="dfo") + shutter(rx + 230, 480, r=44) + round_btn(rx + 400, 480, ic_flip(rx + 400, 480), r=24)
    b += look_chip(560, on=look, xr=446)   # 半分折り：倍率と同じ行の右（プレビューのある左半分の中。折り目にかけない）
    return doc(w, h, GROUND, b, "iPhone Duo 内側 横 半分折り S-01" + (" 写り" if look else ""), home=False)


def ipad_landscape(look=False):
    w, h = 1376, 1032
    b = scene(0, 0, w, h, "ip") + grid(0, 0, w, h) + ic_level(688, 516, 120)
    b += f'<rect x="1250" y="24" width="112" height="{h-48}" rx="56" fill="{PILL}"/>'
    b += f'<rect x="20" y="29" width="96" height="34" rx="17" fill="{PILL}"/>'
    b += ic_silent(32, 37) + T(60, 52, "無音", 15, INK, 600, bg=PILL) + chip(588, 46, "HEIF 48MP", fill=PILL) + chip(678, 46, "4:3", fill=PILL, w=56)
    b += zoom_pill(618, 980, ["0.5", "1", "2"], "1") + pro_toggle(20, 100, False, w=54)
    cx = 1306
    b += round_btn(cx, 60, ic_gear(cx, 60)) + round_btn(cx, 110, ic_torch(cx, 110)) + round_btn(cx, 160, ic_timer(cx, 159))
    for i, m in enumerate(["書類", "ポートレート", "写真", "ビデオ", "スロー"]):
        on = m == "写真"
        b += T(cx, 390 + i * 34, m, 13 if len(m) > 3 else 15, INK if on else DIM, 700 if on else 500, "middle", bg=PILL)
    b += shutter(cx, 620, r=40)
    b += round_btn(cx, 730, ic_flip(cx, 730), r=24)
    b += thumb(cx - 24, 930, s=48, uid="ipl")
    b += look_chip(980, on=look, xr=1234)
    return doc(w, h, GROUND, b, "iPad 横 S-01" + (" 写り" if look else ""), home=False)


def ipad_narrow(look=False):
    w, h = 600, 1032
    b = scene(0, 80, 600, 800, "ipn") + grid(0, 80, 600, 800) + ic_level(300, 480)
    b += ic_silent(22, 33) + T(50, 48, "無音", 15, INK, 600)
    b += chip(250, 42, "HEIF 48MP") + chip(340, 42, "4:3", w=56)
    b += round_btn(560, 42, ic_gear(560, 42)) + round_btn(508, 42, ic_torch(508, 42)) + round_btn(456, 42, ic_timer(456, 41))
    b += zoom_pill(300, 840, ["0.5", "1", "2"], "1") + pro_toggle(16, 110, False, w=54)
    b += mode_row(912, "写真", cx=300, width=600, modes=["書類", "ポートレート", "写真", "ビデオ", "スロー"])
    b += thumb(60, 942, uid="ipn") + shutter(300, 966, r=34) + round_btn(540, 966, ic_flip(540, 966), r=22)
    b += look_chip(840, on=look, xr=584)
    return doc(w, h, GROUND, b, "iPad 細いウィンドウ S-01" + (" 写り" if look else ""), home=True)


# ============================================================
# F32 構図の線と枠（線 13・枠 7。docs/06 §3.4）
# ============================================================
PHI = (1 + 5 ** 0.5) / 2
GUIDE_LINES = [("thirds", "三分割", "縦と横を 3 等分"), ("golden", "黄金比", "端から 38.2% と 61.8% に線"),
               ("cross", "中心の十字", "真ん中に縦と横の線"), ("grid4", "方眼", "縦と横を 4 等分"),
               ("grid6", "細かい方眼", "縦と横を 6 等分"), ("diag", "対角線", "角から角へ 2 本"),
               ("d45", "45 度の線", "4 つの角から 45 度"), ("tri", "三角", "対角線と、そこへの垂線"),
               ("spiral", "らせん", "黄金比の渦。枠の形に合わせて伸ばす"), ("circle", "中心の円", "真ん中に円"),
               ("radial", "放射", "中心から 30 度ごと"), ("sym", "左右対称", "真ん中に縦の線 1 本"),
               ("horizon", "地平線", "3 分の 1 と 3 分の 2 に横の線")]
# 枠：(キー, 名前, 説明, 横÷縦。None は内側の枠)
GUIDE_FRAMES = [("none", "なし", "枠を重ねません", 0), ("1:1", "正方形", "1:1", 1.0), ("4:5", "縦長 4:5", "4:5", 0.8),
                ("9:16", "縦長 9:16", "9:16", 9 / 16), ("16:9", "横長 16:9", "16:9", 16 / 9), ("2:1", "横長 2:1", "2:1", 2.0),
                ("2.39:1", "映画の横長", "2.39:1", 2.39), ("inner", "内側の枠", "93% と 90% の二重の枠", None)]
# SNS の目安（F18）。アプリでは各サービスの名前を出す（docs/02 F18）。見本ではサービス名を書かない決まりなので A・B・C にした
GUIDE_SNS = [("sns-a", "SNS の目安 A", "ビデオで、文字やボタンに隠れやすい所"), ("sns-b", "SNS の目安 B", "同上（別のサービスの値）"),
             ("sns-c", "SNS の目安 C", "同上（広く使われている目安）")]


def _seg_line(x1, y1, x2, y2, c, op, sw):
    return (f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{c}" stroke-opacity="{op}" '
            f'stroke-width="{sw}" stroke-linecap="round"/>')


def _ray(x, y, w, h, ox, oy, ang):
    """(ox, oy) から角度 ang（度）の方向へ、四角の端までの点。"""
    dx, dy = math.cos(math.radians(ang)), math.sin(math.radians(ang))
    ts = []
    if abs(dx) > 1e-9:
        ts += [(x - ox) / dx, (x + w - ox) / dx]
    if abs(dy) > 1e-9:
        ts += [(y - oy) / dy, (y + h - oy) / dy]
    t = min(t for t in ts if t > 1e-6)
    return ox + dx * t, oy + dy * t


def spiral_pts(x, y, w, h, turn=0):
    """黄金比のらせん。黄金長方形で作り、枠（x, y, w, h）の形に合わせて伸ばす。turn は向き（0〜3：左右・上下の反転）。"""
    rx, ry, rw, rh = 0.0, 0.0, PHI, 1.0
    pts = []
    for i in range(9):
        d = i % 4
        if d == 0:
            s = rh; c = (rx + s, ry + s); a0, a1 = 180, 270; rx, rw = rx + s, rw - s
        elif d == 1:
            s = rw; c = (rx, ry + s); a0, a1 = 270, 360; ry, rh = ry + s, rh - s
        elif d == 2:
            s = rh; c = (rx + rw - s, ry); a0, a1 = 0, 90; rw = rw - s
        else:
            s = rw; c = (rx + rw, ry + rh - s); a0, a1 = 90, 180; rh = rh - s
        for k in range(13):
            a = math.radians(a0 + (a1 - a0) * k / 12)
            pts.append((c[0] + s * math.cos(a), c[1] + s * math.sin(a)))
    portrait = h > w
    out = []
    for u, v in pts:
        if portrait:      # 縦長の枠では黄金長方形を立てる
            u, v = v * PHI, u / PHI
        nu, nv = u / PHI, v
        if turn & 1:
            nu = 1 - nu
        if turn & 2:
            nv = 1 - nv
        out.append((x + nu * w, y + nv * h))
    return out


def guide_lines(kind, x, y, w, h, c=INK, op=0.38, sw=1.0, turn=0):
    """構図の線（プレビューに重ねる。写真にもビデオにも写さない）。"""
    L = lambda x1, y1, x2, y2: _seg_line(x1, y1, x2, y2, c, op, sw)
    b = ""
    if kind in ("thirds", "golden", "grid4", "grid6"):
        fr = {"thirds": (1 / 3, 2 / 3), "golden": (0.382, 0.618), "grid4": (.25, .5, .75),
              "grid6": tuple(i / 6 for i in range(1, 6))}[kind]
        for f in fr:
            b += L(x + w * f, y, x + w * f, y + h) + L(x, y + h * f, x + w, y + h * f)
    elif kind == "cross":
        b += L(x + w / 2, y, x + w / 2, y + h) + L(x, y + h / 2, x + w, y + h / 2)
    elif kind == "diag":
        b += L(x, y, x + w, y + h) + L(x + w, y, x, y + h)
    elif kind == "d45":
        for ox, oy, a in ((x, y, 45), (x + w, y, 135), (x, y + h, -45), (x + w, y + h, -135)):
            ex, ey = _ray(x, y, w, h, ox, oy, a)
            b += L(ox, oy, ex, ey)
    elif kind == "tri":
        ax_, ay_, bx_, by_ = (x, y, x + w, y + h) if turn % 2 == 0 else (x + w, y, x, y + h)
        b += L(ax_, ay_, bx_, by_)
        dx, dy = bx_ - ax_, by_ - ay_
        for px, py in ((x + w, y), (x, y + h)) if turn % 2 == 0 else ((x, y), (x + w, y + h)):
            t = ((px - ax_) * dx + (py - ay_) * dy) / (dx * dx + dy * dy)
            b += L(px, py, ax_ + dx * t, ay_ + dy * t)
    elif kind == "spiral":
        pts = spiral_pts(x, y, w, h, turn)
        d = "M" + " L".join(f"{a:.1f} {b_:.1f}" for a, b_ in pts)
        b += f'<path d="{d}" fill="none" stroke="{c}" stroke-opacity="{op}" stroke-width="{sw}" stroke-linejoin="round"/>'
    elif kind == "circle":
        b += f'<circle cx="{x+w/2:.1f}" cy="{y+h/2:.1f}" r="{min(w, h)*0.3:.1f}" fill="none" stroke="{c}" stroke-opacity="{op}" stroke-width="{sw}"/>'
    elif kind == "radial":
        for a in range(0, 360, 30):
            ex, ey = _ray(x, y, w, h, x + w / 2, y + h / 2, a)
            b += L(x + w / 2, y + h / 2, ex, ey)
    elif kind == "sym":
        b += L(x + w / 2, y, x + w / 2, y + h)
    elif kind == "horizon":
        b += L(x, y + h / 3, x + w, y + h / 3) + L(x, y + h * 2 / 3, x + w, y + h * 2 / 3)
    return b


def frame_rects(kind, x, y, w, h):
    """枠の四角（景色に対して決める。縦持ちのプレビューでは横長の枠は横長のまま）。"""
    if kind == "inner":
        return [(x + w * (1 - f) / 2, y + h * (1 - f) / 2, w * f, h * f) for f in (0.93, 0.90)]
    r = dict((k, rr) for k, _, _, rr in GUIDE_FRAMES)[kind]
    if w / h > r:
        fw, fh = h * r, h
    else:
        fw, fh = w, w / r
    return [(x + (w - fw) / 2, y + (h - fh) / 2, fw, fh)]


def guide_frame(kind, x, y, w, h, c=INK, shade=True):
    """枠の目安。切り抜かない（切り抜くのは縦横比 F14）。外側はごく薄く暗くし、線は切り抜きの枠より細く。"""
    if kind == "none":
        return ""
    rs = frame_rects(kind, x, y, w, h)
    b = ""
    if shade and kind != "inner":
        fx, fy, fw, fh = rs[0]
        b += (f'<path d="M{x} {y} H{x+w} V{y+h} H{x} Z M{fx:.1f} {fy:.1f} V{fy+fh:.1f} H{fx+fw:.1f} V{fy:.1f} Z" '
              f'fill="#000" fill-opacity="0.32" fill-rule="evenodd"/>')
    for i, (fx, fy, fw, fh) in enumerate(rs):
        dash = ' stroke-dasharray="5 4"' if kind == "inner" and i == 1 else ""
        b += (f'<rect x="{fx:.1f}" y="{fy:.1f}" width="{fw:.1f}" height="{fh:.1f}" fill="none" stroke="{c}" '
              f'stroke-opacity="0.75" stroke-width="1"{dash}/>')
    return b


def guide_icon(kind, x, y, s, c, bg, frame=False, turn=0):
    """選ぶ画面の小さな図（縦長 3:4 の地に、その線か枠を描く）。"""
    iw, ih = s * 0.75, s
    ix = x + (s - iw) / 2
    b = f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{s*0.22:.1f}" fill="{bg}"/>'
    b += f'<rect x="{ix:.1f}" y="{y:.1f}" width="{iw:.1f}" height="{ih:.1f}" fill="none" stroke="{c}" stroke-opacity="0.45" stroke-width="1"/>'
    if frame:
        if kind.startswith("sns"):
            b += f'<rect x="{ix:.1f}" y="{y+ih*0.78:.1f}" width="{iw:.1f}" height="{ih*0.22:.1f}" fill="{c}" fill-opacity="0.35"/>'
            b += f'<rect x="{ix+iw*0.8:.1f}" y="{y+ih*0.3:.1f}" width="{iw*0.2:.1f}" height="{ih*0.48:.1f}" fill="{c}" fill-opacity="0.35"/>'
        elif kind == "none":
            b += _seg_line(ix + 3, y + ih - 3, ix + iw - 3, y + 3, c, 0.6, 1.2)
        else:
            for i, (fx, fy, fw, fh) in enumerate(frame_rects(kind, ix, y, iw, ih)):
                b += (f'<rect x="{fx:.1f}" y="{fy:.1f}" width="{fw:.1f}" height="{fh:.1f}" fill="none" stroke="{c}" '
                      f'stroke-width="1.4"{" stroke-dasharray=\"2 2\"" if i else ""}/>')
    elif kind == "none":
        b += _seg_line(ix + 3, y + ih - 3, ix + iw - 3, y + 3, c, 0.6, 1.2)
    else:
        b += guide_lines(kind, ix, y, iw, ih, c, 1.0, 1.2, turn)
    return b


def camera_guides(state):
    """カメラ画面に構図の線と枠を重ねた見本（F32）。state: golden（黄金比＋1:1）/ spiral（らせん＋2.39:1）/
    radial（放射＋内側の枠）/ r45（縦横比 4:5。線は切り抜きの内側、枠は出さない）"""
    b = scene(0, PY, 440, PH, "g" + state)
    line, frame = {"golden": ("golden", "1:1"), "spiral": ("spiral", "2.39:1"), "radial": ("radial", "inner"),
                   "r45": ("spiral", None)}[state]
    if state == "r45":
        cx0, cy0, cw, ch = 0, PY + 18.5, 440, 550
        for my, mh in ((PY, 18.5), (cy0 + ch, PY + PH - cy0 - ch)):
            b += f'<rect x="0" y="{my:.1f}" width="440" height="{mh:.1f}" fill="#000" fill-opacity="0.7"/>'
        b += f'<rect x="0" y="{cy0}" width="440" height="{ch}" fill="none" stroke="{INK}" stroke-opacity="0.6" stroke-width="1"/>'
        b += guide_lines(line, cx0, cy0, cw, ch)
    else:
        b += guide_frame(frame, 0, PY, 440, PH)
        b += guide_lines(line, 0, PY, 440, PH)
    b += ic_level(220, 405)
    b += top_row("HEIF 48MP", ratio="4:5" if state == "r45" else "4:3")
    zy = 660 if state != "r45" else min(660, PY + 18.5 + 550 - 34)
    b += zoom_pill(220, zy, ["0.5", "1", "2"], "1") + look_chip(zy)
    b += pro_toggle(16, (PY + 18.5 if state == "r45" else PY) + 30, False, w=54)   # おまかせ（LUT は出さない）
    b += mode_row(760, "写真")
    b += thumb(40, 812, uid="g" + state) + shutter(220, 836) + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


def guide_settings(mode, part="lines", ax5=False):
    """S-12 構図の線と枠（設定の中で進む画面）。part: lines（上：線を表示と線 13）/ frames（下へ送った：枠と SNS の目安）"""
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_chev_left(36, 84, p["LABEL"]), p)
    b += T(220, 90, "構図の線と枠", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    icon_bg = p["BG"]
    check = p["ACC"] if mode == "light" else "#409CFF"
    if mode == "light":
        check = "#0062CC"
    if ax5:
        # 最大の文字サイズ（Body 53pt・Footnote 44pt）。名前と説明は折り返して省かない。図は名前の左上に残す
        y = 128
        b += f'<rect x="16" y="{y}" width="408" height="150" rx="14" fill="{p["CELL"]}"/>'
        b += T(32, y + 66, "線を表示", 53, p["LABEL"], 400, bg=p["CELL"])
        b += toggle(32, y + 96, True, p)
        y += 172
        b += T(32, y, "構図の線", 13, p["SUB"], 600, bg=p["BG"])
        b += f'<rect x="16" y="{y+12}" width="408" height="{956-y-12}" rx="14" fill="{p["CELL"]}"/>'
        rows = [("thirds", "三分割", ["縦と横を", "3 等分"], True), ("golden", "黄金比", ["端から 38.2%", "と 61.8% に線"], False)]
        yy = y + 28
        for k, (kind, name, desc, on) in enumerate(rows):
            if k:
                b += f'<line x1="32" y1="{yy-14}" x2="424" y2="{yy-14}" stroke="{p["SEP"]}"/>'
            b += guide_icon(kind, 32, yy, 36, p["LABEL"], p["CHIP"])
            b += T(32, yy + 96, name, 53, p["LABEL"], 700 if on else 400, bg=p["CELL"])
            if on:
                b += ic_check(396, yy + 18, check, 1.3)
            for j, ln in enumerate(desc):
                b += T(32, yy + 150 + j * 52, ln, 44, p["SUB"], 400, bg=p["CELL"])
            yy += 150 + len(desc) * 52 + 10
        return b
    if part == "lines":
        y = 128
        b += f'<rect x="16" y="{y}" width="408" height="52" rx="14" fill="{p["CELL"]}"/>'
        b += T(32, y + 32, "線を表示", 17, p["LABEL"], 400, bg=p["CELL"])
        b += toggle(345, y + 12, True, p)
        for k, ln in enumerate(["プレビューに重ねるだけで、写真とビデオには写りません。", "書類のモードでは出しません。"]):
            b += T(32, y + 74 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
        y += 116
        b += T(32, y + 18, "構図の線（1 つ選ぶ）", 13, p["SUB"], 600, bg=p["BG"])
        y += 28
        sel = "spiral"
        b += f'<rect x="16" y="{y}" width="408" height="{956-y}" rx="14" fill="{p["CELL"]}"/>'
        ry = y
        for i, (kind, name, desc) in enumerate(GUIDE_LINES):
            on = kind == sel
            rh = 60 + (52 if on else 0)
            if ry + rh > 940:
                break
            if i:
                b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
            b += guide_icon(kind, 32, ry + 12, 36, p["LABEL"], p["CHIP"])
            b += T(84, ry + 27, name, 17, p["LABEL"], 700 if on else 400, bg=p["CELL"])
            b += T(84, ry + 47, desc, 13, p["SUB"], 400, bg=p["CELL"])
            if on:
                b += ic_check(398, ry + 30, check)
                # 向きの選択（らせんは 4 つ、三角は 2 つ）。選んでいる行の中にだけ出す
                b += T(84, ry + 84, "向き", 13, p["SUB"], 600, bg=p["CELL"])
                sx = 128
                b += f'<rect x="{sx}" y="{ry+62}" width="{4*52+8}" height="40" rx="20" fill="{p["CHIP"]}"/>'
                for t in range(4):
                    cx = sx + 4 + t * 52
                    if t == 0:
                        b += f'<rect x="{cx}" y="{ry+66}" width="52" height="32" rx="16" fill="{p["CELL"]}" stroke="{p["SEP"]}"/>'
                    pts = spiral_pts(cx + 14, ry + 70, 24, 24 / PHI * 1.0 + 6, t)
                    d = "M" + " L".join(f"{a:.1f} {b_:.1f}" for a, b_ in pts)
                    b += f'<path d="{d}" fill="none" stroke="{p["LABEL"]}" stroke-width="1.4"/>'
            ry += rh
        return b
    # frames：下へ送った位置。ナビゲーションの下は枠の節から
    y = 116
    b += T(32, y + 18, "枠（1 つ選ぶ。SNS の目安も含む）", 13, p["SUB"], 600, bg=p["BG"])
    y += 28
    rows = GUIDE_FRAMES
    b += f'<rect x="16" y="{y}" width="408" height="{len(rows)*60}" rx="14" fill="{p["CELL"]}"/>'
    for i, (kind, name, desc, _) in enumerate(rows):
        ry = y + i * 60
        on = kind == "none"
        if i:
            b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
        b += guide_icon(kind, 32, ry + 12, 36, p["LABEL"], p["CHIP"], frame=True)
        b += T(84, ry + 27, name, 17, p["LABEL"], 700 if on else 400, bg=p["CELL"])
        b += T(84, ry + 47, desc, 13, p["SUB"], 400, bg=p["CELL"], font=NUM)
        if on:
            b += ic_check(398, ry + 30, check)
    y += len(rows) * 60 + 14
    b += T(32, y + 18, "SNS の目安（ビデオ）", 13, p["SUB"], 600, bg=p["BG"])
    y += 28
    b += f'<rect x="16" y="{y}" width="408" height="{len(GUIDE_SNS)*60}" rx="14" fill="{p["CELL"]}"/>'
    for i, (kind, name, desc) in enumerate(GUIDE_SNS):
        ry = y + i * 60
        if i:
            b += f'<line x1="76" y1="{ry}" x2="424" y2="{ry}" stroke="{p["SEP"]}" stroke-width="0.8"/>'
        b += guide_icon(kind, 32, ry + 12, 36, p["LABEL"], p["CHIP"], frame=True)
        b += T(84, ry + 27, name, 17, p["LABEL"], 400, bg=p["CELL"])
        b += T(84, ry + 47, desc, 13, p["SUB"], 400, bg=p["CELL"])
    y += len(GUIDE_SNS) * 60
    for k, ln in enumerate(["枠は目安で、切り抜きません（切り抜くのは縦横比）。",
                            "縦横比が 4:3 以外のときは出しません。",
                            "横に持つと、枠も景色に合わせて回ります。"]):
        b += T(32, y + 22 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
    return b


# ============================================================
# F21〜F25 プロ（見本 3 案。docs/06 §7.1。2026-12-11 に案 A に決定。案 A は下の camera_pro_a で描く）
# 案 A：切り替えはプレビューの左上（数値の帯の左端）、操作の帯は LUT の帯と同じ形（下）
# 案 B：切り替えは上の行、操作の帯は押した値の下に垂れる細い帯（上）
# 案 C：切り替えはモードの列の左端、操作の帯はモードの列の場所に収まる横長の目盛り（下の端）
# ============================================================
SS_STOPS = ["1/8", "1/10", "1/13", "1/15", "1/20", "1/25", "1/30", "1/40", "1/50", "1/60", "1/80", "1/100",
            "1/125", "1/160", "1/200", "1/250", "1/320", "1/400", "1/500"]
PRO_ZOOMS = ["0.5", "1", "4"]   # プロではレンズ 1 本ずつ（超広角・広角・望遠）


def pro_cells(state):
    """数値の帯の値：(見出し, 値, 手動か)。state: on（WB を手動にした）/ ss（シャッター速度を手動にして目盛りを開いた）"""
    if state == "ss":
        return [("ISO", "800", False), ("SS", "1/60", True), ("WB", "4200K", True), ("EV", "−0.3", False), ("ピント", "自動", False)]
    return [("ISO", "400", False), ("SS", "1/60", False), ("WB", "4200K", True), ("EV", "±0.0", False), ("ピント", "自動", False)]


def pro_toggle(x, cy, on, w=54, size=15):
    """プロの切り替え（いまのカプセルと同じ形。オフはガラス、オンは白地に黒）。"""
    return chip(x + w / 2, cy, "プロ", fill=INK if on else PILL, size=size, w=w, fg="#000" if on else INK)


def pro_band(y, opt, state, view_open=False):
    """プロの数値の帯（プレビューの上端）。値はそれぞれ押せる。手動の値は白地に黒。右端に「表示」。"""
    b = f'<rect x="16" y="{y+6}" width="408" height="48" rx="24" fill="{PILL}"/>'
    x0 = 24
    if opt == "a":   # 案 A：帯の左端に切り替え
        b += pro_toggle(22, y + 30, True, w=48, size=13)
        x0 = 72
    vx = 370
    on = view_open
    b += chip(vx + 23, y + 30, "表示", fill=INK if on else SURF, size=13, w=46, fg="#000" if on else INK)
    cells = pro_cells(state)
    cw = (vx - 6 - x0) / len(cells)
    for i, (lab, val, man) in enumerate(cells):
        cx = x0 + cw * i + cw / 2
        bg = PILL
        if man:
            b += f'<rect x="{cx-cw/2+3:.1f}" y="{y+11}" width="{cw-6:.1f}" height="38" rx="11" fill="{INK}"/>'
            bg = INK
        if state == "ss" and lab == "SS":   # 目盛りを開いている値：外側に輪
            b += f'<rect x="{cx-cw/2+1:.1f}" y="{y+8}" width="{cw-2:.1f}" height="44" rx="14" fill="none" stroke="{INK}" stroke-width="1.5"/>'
        fg = "#000" if man else INK
        sub = "#3A3A3C" if man else DIM
        b += T(round(cx, 1), y + 25, lab, 11, sub, 600, "middle", bg=bg)
        b += T(round(cx, 1), y + 43, val, 14, fg, 700 if man else 600, "middle", bg=bg, font=NUM)
    return b


def ss_ruler(x0, x1, y, sel="1/60", step=14, tall=14, label_size=12, bg=PILL, uid="r"):
    """シャッター速度の目盛り（1/3 段ずつ。数字は 1 段ごと）。いまの値は真ん中の白い線。"""
    i0 = SS_STOPS.index(sel)
    cx = (x0 + x1) / 2
    b = f'<defs><clipPath id="rc{uid}"><rect x="{x0}" y="{y-4}" width="{x1-x0}" height="{tall+30}"/></clipPath></defs><g clip-path="url(#rc{uid})">'
    for i, s in enumerate(SS_STOPS):
        x = cx + (i - i0) * step
        if x < x0 - 1 or x > x1 + 1:
            continue
        major = s in ("1/8", "1/15", "1/30", "1/60", "1/125", "1/250", "1/500")
        b += _seg_line(x, y, x, y + (tall if major else tall * 0.55), INK, 0.9 if major else 0.45, 1.5 if major else 1)
        if major and s != sel and abs(x - cx) > 24 and x0 + 16 < x < x1 - 16:
            b += T(round(x, 1), y + tall + 16, s, label_size, DIM, 500, "middle", bg=bg, font=NUM)
    b += '</g>'
    b += f'<rect x="{cx-1.5}" y="{y-6}" width="3" height="{tall+10}" rx="1.5" fill="{INK}"/>'
    return b


def pm_btn(cx, cy, plus, r=18, fill=SURF):
    s = f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}"/>'
    s += f'<path d="M{cx-7} {cy} h14{"" if not plus else f" M{cx} {cy-7} v14"}" stroke="{INK}" stroke-width="2.2" stroke-linecap="round"/>'
    return s


def ctrl_band(opt):
    """操作の帯（シャッター速度）。目盛り・いまの値・「自動」・＋−・注意の 1 行。"""
    note = "手動のあいだは複数枚の合成が効きません"
    if opt == "a":   # LUT の帯と同じ形・同じ場所（ボタンの行の上）
        H = 146
        y0 = 660 - 38 - H
        b = f'<rect x="12" y="{y0}" width="416" height="{H}" rx="24" fill="{PILL}"/>'
        b += T(32, y0 + 32, "シャッター速度", 13, DIM, 600, bg=PILL)
        b += T(220, y0 + 36, "1/60", 22, INK, 700, "middle", bg=PILL, font=NUM)
        b += chip(384, y0 + 28, "自動", fill=SURF, size=13, w=60)
        b += pm_btn(42, y0 + 84, False) + pm_btn(398, y0 + 84, True)
        b += ss_ruler(70, 370, y0 + 66, uid="a")
        b += T(32, y0 + 128, note, 13, DIM, 500, bg=PILL)
        return b
    if opt == "b":   # 押した値（SS）の下に垂れる細い帯
        y0 = PY + 6 + 48 + 10
        H = 128
        sx = 24 + (370 - 6 - 24) / 5 * 1.5
        b = f'<path d="M{sx-9:.1f} {y0} L{sx:.1f} {y0-8} L{sx+9:.1f} {y0} Z" fill="{PILL}"/>'
        b += f'<rect x="16" y="{y0}" width="408" height="{H}" rx="22" fill="{PILL}"/>'
        b += T(32, y0 + 28, "シャッター速度", 13, DIM, 600, bg=PILL)
        b += chip(384, y0 + 24, "自動", fill=SURF, size=13, w=60)
        b += pm_btn(42, y0 + 70, False, r=16) + pm_btn(398, y0 + 70, True, r=16)
        b += ss_ruler(68, 372, y0 + 56, uid="b")
        b += T(32, y0 + 114, note, 13, DIM, 500, bg=PILL)
        return b
    # c：モードの列の場所（シャッターの真上）に収まる横長の目盛り。開いているあいだモードの列は隠す
    y0, H = 598, 184
    b = f'<rect x="12" y="{y0}" width="416" height="{H}" rx="28" fill="{PILL}"/>'
    b += T(32, y0 + 32, "シャッター速度", 13, DIM, 600, bg=PILL)
    b += chip(384, y0 + 28, "自動", fill=SURF, size=13, w=60)
    b += pm_btn(52, y0 + 76, False, r=20) + pm_btn(388, y0 + 76, True, r=20)
    b += T(220, y0 + 86, "1/60", 28, INK, 700, "middle", bg=PILL, font=NUM)
    b += ss_ruler(28, 412, y0 + 108, step=18, tall=20, uid="c")
    b += T(32, y0 + 168, note, 13, DIM, 500, bg=PILL)
    return b


def view_band_body(y0, sel_line="golden", sel_frame="none", checks=("分布",)):
    """表示の帯の中身：確認の表示 3 つのオン・オフ、構図の線の並び、枠の並び。高さ 266。"""
    b = T(32, y0 + 28, "確認の表示", 13, DIM, 600, bg=PILL)
    x = 28
    for key, lab in (("縁取り", "ピントの縁取り"), ("縞", "白とびの縞"), ("分布", "明るさの分布")):
        w = len(lab) * 13 + 26
        on = key in checks
        b += chip(x + w / 2, y0 + 56, lab, fill=INK if on else SURF, size=13, w=w, fg="#000" if on else INK)
        x += w + 8
    for row, (title, items, sel, is_frame) in enumerate((
            ("構図の線", [("none", "なし")] + [(k, n) for k, n, _ in GUIDE_LINES], sel_line, False),
            ("枠", [(k, d if k not in ("none", "inner") else n) for k, n, d, _ in GUIDE_FRAMES] + [(k, n.replace("SNS の目安 ", "SNS ")) for k, n, _ in GUIDE_SNS], sel_frame, True))):
        ry = y0 + 102 + row * 100
        b += T(32, ry, title, 13, DIM, 600, bg=PILL)
        b += f'<defs><clipPath id="vb{row}{y0}"><rect x="12" y="{ry+6}" width="416" height="80"/></clipPath></defs><g clip-path="url(#vb{row}{y0})">'
        for i, (k, n) in enumerate(items):
            cx = 52 + i * 70
            if cx - 22 > 428:
                break
            b += guide_icon(k, cx - 20, ry + 12, 40, INK, SURF, frame=is_frame)
            if k == sel:
                b += f'<rect x="{cx-24}" y="{ry+8}" width="48" height="48" rx="12" fill="none" stroke="{INK}" stroke-width="2.5"/>'
            if cx + 30 <= 428:
                b += T(cx, ry + 74, n, 11, INK if k == sel else DIM, 700 if k == sel else 500, "middle", bg=PILL, font=NUM)
        b += '</g>'
    return b


VIEW_H = 300


def view_band(opt):
    if opt == "a":
        y0 = 660 - 38 - VIEW_H
    elif opt == "b":
        y0 = PY + 6 + 48 + 10
    else:
        y0 = 784 - VIEW_H
    b = ""
    if opt == "b":
        b += f'<path d="M{393-9} {y0} L393 {y0-8} L{393+9} {y0} Z" fill="{PILL}"/>'
    b += f'<rect x="12" y="{y0}" width="416" height="{VIEW_H}" rx="{28 if opt == "c" else 24}" fill="{PILL}"/>'
    b += view_band_body(y0)
    return b, y0


def histogram(x, y, w=96, h=48):
    """明るさの分布（上の角に小さく）。暗い場面なので山は左寄り。"""
    b = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{PILL}"/>'
    pts = []
    for i in range(41):
        t = i / 40
        v = 0.85 * math.exp(-((t - 0.28) / 0.13) ** 2) + 0.35 * math.exp(-((t - 0.62) / 0.08) ** 2) + 0.05
        pts.append((x + 6 + t * (w - 12), y + h - 6 - v * (h - 14)))
    d = f"M{x+6} {y+h-6} " + " ".join(f"L{a:.1f} {c:.1f}" for a, c in pts) + f" L{x+w-6} {y+h-6} Z"
    return b + f'<path d="{d}" fill="{INK}" fill-opacity="0.75"/>'


def pro_top_row_b(on):
    """案 B の上の行：切り替えを入れるため「無音」の文字を外して記号だけにする（読み上げは「無音」）。"""
    b = ic_silent(14, 70)
    fw = len("HEIF 48MP") * 8.6 + 24
    b += chip(44 + fw / 2, 79, "HEIF 48MP", w=fw)
    rw = len("4:3") * 8.6 + 24
    b += chip(44 + fw + 8 + rw / 2, 79, "4:3", w=rw)
    b += pro_toggle(44 + fw + 8 + rw + 10, 79, on, w=54)
    for kind, x in zip(("timer", "torch", "gear"), (300, 352, 404)):
        icon = ic_timer(x, 78) if kind == "timer" else ic_torch(x, 79) if kind == "torch" else ic_gear(x, 79)
        b += round_btn(x, 79, icon)
    return b


def camera_pro(opt, state):
    """S-01 プロの見本。opt: a / b / c。state: off（おまかせ）/ on（プロ。値を押せる）/ ss（操作の帯：シャッター速度）/ view（表示の帯）"""
    if opt == "a":   # 案 A（決定）は camera_pro_a で描く（LUT はプロのときだけ）
        return camera_pro_a(GL, state)
    pro = state != "off"
    b = scene(0, PY, 440, PH, f"pro{opt}{state}")
    line = "golden" if state == "view" else "thirds"
    b += guide_lines(line, 0, PY, 440, PH)
    b += ic_level(220, 405)
    b += pro_top_row_b(pro) if opt == "b" else top_row("HEIF 48MP", ratio="4:3")
    if opt == "a" and not pro:   # 案 A：おまかせのあいだ、切り替えだけがプレビューの左上に残る
        b += pro_toggle(16, PY + 30, False, w=54)
    if pro:
        b += pro_band(PY, opt, state, view_open=(state == "view"))
    zooms = PRO_ZOOMS if pro else ["0.5", "1", "2"]
    hide_mode = opt == "c" and state in ("ss", "view")
    if state == "ss":
        b += ctrl_band(opt)
    elif state == "view":
        vb, vy = view_band(opt)
        b += histogram(316, PY + 62) if opt != "b" else histogram(316, vy + VIEW_H + 10)
        b += vb
    if not hide_mode:
        if state in ("off", "on") or opt == "b":
            b += zoom_pill(zoom_cx(zooms, None), 660, zooms, "1")
        if pro:   # LUT はプロのときだけ（2026-12-11 決定）
            b += lut_chip(660)
        if pro:
            b += hud_bottom(724, "残り 2,418 枚", "水平 0.3°")
        if opt == "c":
            b += pro_toggle(16, 755, pro, w=54)
            b += mode_row(760, "写真", left=84)
        else:
            b += mode_row(760, "写真")
    b += thumb(40, 812, uid=f"pro{opt}{state}") + shutter(220, 836) + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


# ============================================================
# プロ 案 A（2026-12-11 決定）の見本。docs/06 §3.3・§5.3・§7.1〜7.3・§8.2
# - LUT はプロのときだけ出す。おまかせでは LUT のボタンを出さない（写りはおまかせにも残す）
# - 写真は iphone-large と iphone-small（狭い画面）で同じ関数を使う。寸法は G に入れる
# ============================================================
GL = dict(W=440, H=956, PY=112, PH=587, top=79, zy=660, info=724, mode=760, sh=836, island=ISLAND)
# 狭い iPhone（393×852）。4:3 のプレビューは 393×524
GS = dict(W=393, H=852, PY=100, PH=524, top=72, zy=590, info=648, mode=682, sh=756, island=(133.5, 11, 126, 37))
PEAK = "#FFD60A"   # ピントの縁取りの色（設定で選ぶ。見本は「黄」。既定の色は実機で決める）
PRO_LENSES = [("0.5", "超広角"), ("1", "広角"), ("4", "望遠")]   # 機種にあるレンズだけを並べる


def top_row_g(G, fmt, ratio="4:3"):
    """上の行。iphone-large は既存の top_row。狭い画面はカプセルの左右の余白を詰めて同じ並びに収める。"""
    if G["W"] == 440:
        return top_row(fmt, ratio=ratio)
    y = G["top"]
    b = ic_silent(18, y - 9) + T(44, y + 6, "無音", 15, INK, 600)
    fw = len(fmt) * 8.6 + 16
    b += chip(84 + fw / 2, y, fmt, w=fw)
    rw = len(ratio) * 8.6 + 16
    b += chip(84 + fw + 6 + rw / 2, y, ratio, w=rw)
    W_ = G["W"]
    for kind, x in zip(("timer", "torch", "gear"), (W_ - 132, W_ - 84, W_ - 36)):
        icon = ic_timer(x, y - 1) if kind == "timer" else ic_torch(x, y) if kind == "torch" else ic_gear(x, y)
        b += round_btn(x, y, icon)
    return b


def pro_band_g(G, y, cells, toggle=True, view_open=False):
    """数値の帯（プロ）。cells: (見出し, 値, 手動か, 帯を開いているか)。toggle=False は録画中（切り替えを隠す）。"""
    W_ = G["W"]
    b = f'<rect x="16" y="{y+6}" width="{W_-32}" height="48" rx="24" fill="{PILL}"/>'
    x0 = 24
    if toggle:
        b += pro_toggle(22, y + 30, True, w=48, size=13)
        x0 = 72
    narrow = W_ < 420   # 狭い画面：「表示」は記号だけ（square.grid.3x3。読み上げは「表示」）にして値の幅を空ける
    vx = W_ - (58 if narrow else 70)
    if narrow:
        c = "#000" if view_open else INK
        b += f'<circle cx="{vx+18}" cy="{y+30}" r="18" fill="{INK if view_open else SURF}"/>'
        b += f'<rect x="{vx+11}" y="{y+23}" width="14" height="14" rx="2" fill="none" stroke="{c}" stroke-width="1.6"/>'
        b += f'<path d="M{vx+15.7} {y+23} v14 M{vx+20.3} {y+23} v14 M{vx+11} {y+27.7} h14 M{vx+11} {y+32.3} h14" stroke="{c}" stroke-width="1.2"/>'
    else:
        b += chip(vx + 23, y + 30, "表示", fill=INK if view_open else SURF, size=13, w=46, fg="#000" if view_open else INK)
    cw = (vx - 6 - x0) / len(cells)
    for i, (lab, val, man, opn) in enumerate(cells):
        cx = x0 + cw * i + cw / 2
        bg = PILL
        if man:
            b += f'<rect x="{cx-cw/2+3:.1f}" y="{y+11}" width="{cw-6:.1f}" height="38" rx="11" fill="{INK}"/>'
            bg = INK
        if opn:   # 操作の帯を開いている値：外側に白い輪
            b += f'<rect x="{cx-cw/2+1:.1f}" y="{y+8}" width="{cw-2:.1f}" height="44" rx="14" fill="none" stroke="{INK}" stroke-width="1.5"/>'
        b += T(round(cx, 1), y + 25, lab, 11, "#3A3A3C" if man else DIM, 600, "middle", bg=bg)
        b += T(round(cx, 1), y + 43, val, 14 if len(val) < 5 or cw > 54 else 13, "#000" if man else INK, 700 if man else 600, "middle", bg=bg, font=NUM)
    return b


def lens_pill(cx, cy, sel="1"):
    """プロのレンズの選び方：倍率のカプセルが、機種のレンズ（超広角・広角・望遠）を 1 本ずつ選ぶものになる。"""
    sw_, gap = 64, 4
    n = len(PRO_LENSES)
    tw = n * sw_ + (n - 1) * gap
    gx = cx - tw / 2
    b = f'<rect x="{gx-6:.1f}" y="{cy-26}" width="{tw+12}" height="52" rx="26" fill="{PILL}"/>'
    for i, (z, cap) in enumerate(PRO_LENSES):
        x = gx + i * (sw_ + gap)
        c = x + sw_ / 2
        on = z == sel
        bg = PILL
        if on:
            b += f'<rect x="{x:.1f}" y="{cy-21}" width="{sw_}" height="42" rx="21" fill="{SURF}"/>'
            bg = SURF
        b += T(round(c, 1), cy + 1, z + ("×" if on else ""), 14 if on else 13, INK, 700 if on else 500, "middle", bg=bg, font=NUM)
        b += T(round(c, 1), cy + 16, cap, 11, INK if on else DIM, 600 if on else 500, "middle", bg=bg)
    return b


def ruler(x0, x1, y, stops, sel, majors, step=14, tall=14, label=None, bg=PILL, uid="r"):
    """目盛り（いまの値は真ん中の白い線。目盛りのほうが左右に動く）。majors の値にだけ数字。"""
    i0 = stops.index(sel)
    cx = (x0 + x1) / 2
    label = label or (lambda s: s)
    b = f'<defs><clipPath id="ru{uid}"><rect x="{x0}" y="{y-4}" width="{x1-x0}" height="{tall+30}"/></clipPath></defs><g clip-path="url(#ru{uid})">'
    for i, s in enumerate(stops):
        x = cx + (i - i0) * step
        if x < x0 - 1 or x > x1 + 1:
            continue
        major = s in majors
        b += _seg_line(x, y, x, y + (tall if major else tall * 0.55), INK, 0.9 if major else 0.45, 1.5 if major else 1)
        if major and s != sel and abs(x - cx) > 22 and x0 + 14 < x < x1 - 14:
            b += T(round(x, 1), y + tall + 16, label(s), 12, DIM, 500, "middle", bg=bg, font=NUM)
    b += '</g>'
    b += f'<rect x="{cx-1.5}" y="{y-6}" width="3" height="{tall+10}" rx="1.5" fill="{INK}"/>'
    return b


def card(G, H, x0=12, x1=None, zy=None):
    """操作の帯の地（LUT・写りの帯と同じ形・同じ場所：ボタンの行の上）。"""
    x1 = x1 or G["W"] - 12
    y0 = (zy or G["zy"]) - 38 - H
    return y0, f'<rect x="{x0}" y="{y0}" width="{x1-x0}" height="{H}" rx="24" fill="{PILL}"/>'


def band_head(x0, x1, y0, title, value=None, chips=(("自動", 60),)):
    b = T(x0 + 20, y0 + 32, title, 13, DIM, 600, bg=PILL)
    if value:
        b += T((x0 + x1) / 2, y0 + 36, value, 22, INK, 700, "middle", bg=PILL, font=NUM)
    xr = x1 - 16
    for lab, w in chips:
        b += chip(xr - w / 2, y0 + 28, lab, fill=SURF, size=13, w=w)
        xr -= w + 8
    return b


ISO_STOPS = ["32", "40", "50", "64", "80", "100", "125", "160", "200", "250", "320", "400", "500", "640", "800",
             "1000", "1250", "1600", "2000", "2500", "3200"]
EV_STOPS = ["−2", "−1.7", "−1.3", "−1", "−0.7", "−0.3", "0", "+0.3", "+0.7", "+1", "+1.3", "+1.7", "+2"]
ANGLE_STOPS = ["45°", "67.5°", "90°", "112.5°", "135°", "157.5°", "180°", "202.5°", "225°", "247.5°", "270°",
               "292.5°", "315°", "337.5°", "360°"]
K_STOPS = [str(k) for k in range(2600, 8001, 200)]
TINT_STOPS = [("+" if v > 0 else "−" if v < 0 else "") + str(abs(v)) for v in range(-50, 51, 5)]
FOCUS_STOPS = [f"{i/20:.2f}" for i in range(21)]


def ctrl_a(G, kind, zy=None, x0=12, x1=None):
    """案 A の操作の帯。kind: ss / iso / ev / meter / wb / focus / angle（ビデオのシャッター角度）。"""
    x1 = x1 or G["W"] - 12
    mid = (x0 + x1) / 2
    rl, rr = x0 + 58, x1 - 58           # 目盛りの左右（＋−の内側）
    if kind == "wb":
        y0, b = card(G, 268, x0, x1, zy)
        b += band_head(x0, x1, y0, "ホワイトバランス", chips=(("自動", 60), ("いまの色で固定", 118)))
        x = x0 + 16
        for lab in ("太陽光", "くもり", "電球", "蛍光灯"):
            w = len(lab) * 13 + 26
            b += chip(x + w / 2, y0 + 72, lab, fill=SURF, size=13, w=w)
            x += w + 8
        for k, (title, val, stops, sel, majors, lab) in enumerate((
                ("色温度", "4200K", K_STOPS, "4200", {"3000", "4000", "5000", "6000", "7000"}, None),
                ("色かぶり（緑 − ＋ 赤紫）", "+5", TINT_STOPS, "+5", {"−50", "−25", "0", "+25", "+50"}, None))):
            ry = y0 + 112 + k * 74
            b += T(x0 + 20, ry, title, 13, DIM, 600, bg=PILL)
            b += T(x1 - 20, ry, val, 15, INK, 700, "end", bg=PILL, font=NUM)
            b += pm_btn(x0 + 30, ry + 28, False, r=16) + pm_btn(x1 - 30, ry + 28, True, r=16)
            b += ruler(rl, rr, ry + 16, stops, sel, majors, step=10 if k == 0 else 12, uid=f"wb{k}{G['W']}{x0}")
        return b
    if kind == "meter":
        y0, b = card(G, 136, x0, x1, zy)
        b += band_head(x0, x1, y0, "露出計", "−0.7", chips=(("自動に戻す", 104),))
        sx0, sx1, sy = x0 + 36, x1 - 36, y0 + 72
        b += f'<line x1="{sx0}" y1="{sy}" x2="{sx1}" y2="{sy}" stroke="{FAINT}" stroke-width="2"/>'
        for i in range(19):
            v = -3 + i / 3
            x = sx0 + (sx1 - sx0) * i / 18
            major = i % 3 == 0
            b += _seg_line(x, sy - (8 if major else 4), x, sy + (8 if major else 4), INK, 0.9 if major else 0.45, 1.5 if major else 1)
            if major:
                b += T(round(x, 1), sy + 26, ("+" if v > 0 else "−" if v < 0 else "") + str(abs(round(v))), 12, DIM, 500, "middle", bg=PILL, font=NUM)
        xv = sx0 + (sx1 - sx0) * (3 - 0.7) / 6
        x0v = (sx0 + sx1) / 2
        b += f'<rect x="{xv:.1f}" y="{sy-3}" width="{x0v-xv:.1f}" height="6" rx="3" fill="{INK}" fill-opacity="0.55"/>'
        b += f'<path d="M{xv-7:.1f} {sy-18} h14 l-7 10 Z" fill="{INK}"/>'
        b += T(x0 + 20, y0 + 124, "両方手動のあいだは、測った明るさとのずれを出します", 13, DIM, 500, bg=PILL)
        return b
    H = 156 if kind == "focus" else 146
    y0, b = card(G, H, x0, x1, zy)
    if kind == "ss":
        b += band_head(x0, x1, y0, "シャッター速度", "1/60")
        b += ruler(rl, rr, y0 + 66, SS_STOPS, "1/60", {"1/8", "1/15", "1/30", "1/60", "1/125", "1/250", "1/500"}, uid=f"ss{G['W']}{x0}")
        note = "手動のあいだは複数枚の合成が効きません"
    elif kind == "iso":
        b += band_head(x0, x1, y0, "ISO", "800")
        b += ruler(rl, rr, y0 + 66, ISO_STOPS, "800", {"50", "100", "200", "400", "800", "1600", "3200"}, uid=f"iso{G['W']}{x0}")
        note = "シャッター速度は自動で合わせます（片方だけ手動）"
    elif kind == "ev":
        b += band_head(x0, x1, y0, "明るさの補正", "−0.3", chips=(("0 に戻す", 80),))
        b += ruler(rl, rr, y0 + 66, EV_STOPS, "−0.3", {"−2", "−1", "0", "+1", "+2"}, step=20, uid=f"ev{G['W']}{x0}")
        note = "シャッター速度と ISO を両方手動にすると露出計になります"
    elif kind == "angle":
        b += band_head(x0, x1, y0, "シャッター角度", "180°")
        b += ruler(rl, rr, y0 + 66, ANGLE_STOPS, "180°", {"90°", "180°", "270°", "360°"}, step=14, uid=f"ang{G['W']}{x0}")
        note = "180° は 1/48 秒（24fps）。動きが自然に流れる目安"
    else:   # focus
        b += band_head(x0, x1, y0, "ピント", "手動")
        b += ruler(rl, rr, y0 + 66, FOCUS_STOPS, "0.15", {"0.00", "0.25", "0.50", "0.75", "1.00"}, step=12, label=lambda s: "", uid=f"fo{G['W']}{x0}")
        b += T(x0 + 30, y0 + 118, "近く", 11, DIM, 500, "middle", bg=PILL) + T(x1 - 30, y0 + 118, "遠く", 11, DIM, 500, "middle", bg=PILL)
        note = "目盛りを動かすあいだ、プレビューを拡大します"
    b += pm_btn(x0 + 30, y0 + 84, False) + pm_btn(x1 - 30, y0 + 84, True)
    b += T(x0 + 20, y0 + H - 18, note, 13, DIM, 500, bg=PILL)
    return b


def cells_a(state):
    """数値の帯の値（見出し, 値, 手動か, 帯を開いているか）。"""
    c = {"ISO": ("400", False), "SS": ("1/60", False), "WB": ("4200K", True), "EV": ("±0.0", False), "ピント": ("自動", False)}
    opened = {"ss": "SS", "iso": "ISO", "wb": "WB", "ev": "EV", "focus": "ピント", "meter": "EV"}.get(state)
    if state == "ss":
        c.update(ISO=("800", False), SS=("1/60", True), EV=("−0.3", False))
    elif state == "iso":
        c.update(ISO=("800", True), SS=("1/30", False))
    elif state == "ev":
        c.update(EV=("−0.3", True))
    elif state == "focus":
        c.update(ピント=("手動", True))
    elif state == "meter":
        c.update(ISO=("400", True), SS=("1/30", True))
    out = []
    for k in ("ISO", "SS", "WB", "EV", "ピント"):
        v, m = c[k]
        lab = "露出計" if (k == "EV" and state == "meter") else k
        if state == "meter" and k == "EV":
            v = "−0.7"
        out.append((lab, v, m, k == opened))
    return out


def scene_zoom(G, k, tx, ty, uid, extra=""):
    """プレビューを拡大した絵（レンズを替えた・ピントの拡大）。新しい座標 = (tx, ty) + k × もとの座標。"""
    W_, PY_, PH_ = G["W"], G["PY"], G["PH"]
    return (f'<defs><clipPath id="zc{uid}"><rect x="0" y="{PY_}" width="{W_}" height="{PH_}"/></clipPath></defs>'
            f'<g clip-path="url(#zc{uid})"><g transform="translate({tx:.1f} {ty:.1f}) scale({k})">'
            f'{scene(0, PY_, W_, PH_, uid)}{extra}</g></g>')


def peaking(G, sw):
    """ピントの縁取り（猫の輪郭に沿った途切れ途切れの線。scene と同じ式で形を出す）。"""
    w, h, x, y = G["W"], G["PH"], 0, G["PY"]
    cx, cy = x + w * 0.52, y + h * 0.63
    hx, hy, hr = cx - w * 0.19, cy - h * 0.035, w * 0.075
    st = f'fill="none" stroke="{PEAK}" stroke-width="{sw}" stroke-dasharray="{sw*3:.2f} {sw*1.4:.2f}" stroke-linecap="round"'
    b = f'<circle cx="{hx:.1f}" cy="{hy:.1f}" r="{hr:.1f}" {st}/>'
    b += f'<path d="M{cx - w*0.245:.1f} {cy - h*0.07:.1f} l {w*0.025:.1f} {-h*0.05:.1f} l {w*0.035:.1f} {h*0.035:.1f}" {st}/>'
    b += f'<path d="M{cx - w*0.165:.1f} {cy - h*0.085:.1f} l {w*0.035:.1f} {-h*0.04:.1f} l {w*0.02:.1f} {h*0.05:.1f}" {st}/>'
    b += f'<path d="M{cx - w*0.215:.1f} {cy - h*0.03:.1f} q 6 4 12 0 M{cx - w*0.175:.1f} {cy - h*0.03:.1f} q 6 4 12 0" {st}/>'
    # 胴は頭の後ろにあるので、頭の円の内側には縁取りを描かない
    b += (f'<defs><clipPath id="pk{w}"><path clip-rule="evenodd" d="M{x-50} {y-50} H{x+w+50} V{y+h+50} H{x-50} Z '
          f'M{hx+hr:.1f} {hy:.1f} A{hr:.1f} {hr:.1f} 0 1 0 {hx-hr:.1f} {hy:.1f} A{hr:.1f} {hr:.1f} 0 1 0 {hx+hr:.1f} {hy:.1f} Z"/></clipPath></defs>')
    b += f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{w*0.24:.1f}" ry="{h*0.085:.1f}" {st} clip-path="url(#pk{w})"/>'
    return b


def info_row(G, left, right):
    W_ = G["W"]
    return T(28, G["info"], left, 13, INK, 600, font=NUM) + T(W_ - 28, G["info"], right, 13, DIM, 500, "end", font=NUM)


def camera_pro_a(G, state):
    """案 A の写真の画面。state: off（おまかせ）/ on / lens / ss / iso / wb / focus / ev / meter / view
    / lut（LUT の帯を開いた。プロのときだけ）/ luton（LUT を当てた）"""
    W_, PY_, PH_, zy = G["W"], G["PY"], G["PH"], G["zy"]
    pro = state != "off"
    uid = f"pa{state}{W_}"
    lut = "しずか" if state in ("lut", "luton") else None
    b = ""
    if state == "lens":   # 望遠に替えた（もとの絵を中央で 2 倍にした近似）
        k = 2.2
        b += scene_zoom(G, k, W_ / 2 * (1 - k), (PY_ + PH_ / 2) * (1 - k) - 40, uid)
    elif state == "focus":   # 目盛りを動かすあいだの拡大（3 倍）とピントの縁取り
        k = 3
        hx = W_ * 0.52 - W_ * 0.19
        hy = PY_ + PH_ * 0.63 - PH_ * 0.035
        tx, ty = W_ / 2 - k * hx, PY_ + PH_ * 0.40 - k * hy
        b += scene_zoom(G, k, tx, ty, uid, peaking(G, 0.55))
    else:
        b += scene(0, PY_, W_, PH_, uid)
    if lut:
        b += lut_tint(0, PY_, W_, PH_, lut)
    if state != "focus":
        b += guide_lines("golden" if state == "view" else "thirds", 0, PY_, W_, PH_)
        if state != "lut":
            b += ic_level(W_ / 2, PY_ + PH_ / 2)
    b += top_row_g(G, "HEIF 48MP")
    if not pro:   # おまかせ：切り替えだけがプレビューの左上に残る。LUT は出さない（写りは出す）
        b += pro_toggle(16, PY_ + 30, False, w=54)
    else:
        b += pro_band_g(G, PY_, cells_a(state), view_open=(state == "view"))
    if state == "focus":
        b += chip(W_ / 2, PY_ + 86, "拡大 3×", fill=PILL, size=13, w=86)
    if state == "lens":
        b += chip(W_ / 2, PY_ + 86, "望遠（4 倍）に替えました。ピントは自動です", fill=PILL, size=13, w=min(W_ - 40, 300))
    band = state in ("ss", "iso", "wb", "focus", "ev", "meter", "view", "lut")
    if state == "lut":   # LUT の帯はボタンの行の上（操作の帯・写りの帯と同じ場所）。LUT のボタンは残り、もう一度押すと閉じる
        b += lut_picker(zy - 38 - 150)
    elif state == "view":
        vb, vy = view_band("a")
        b += histogram(16, PY_ + 64) + vb   # 波形と同じく左上（右上の明かりを隠さない）
    elif band:
        b += ctrl_a(G, state)
    if not band:   # 帯を開いているあいだは倍率（レンズ）を隠す。LUT と写りは残す
        lcx = max(W_ / 2, 16 + lut_chip_w(lut) + 12 + 106) if lut else W_ / 2   # 名前の入った LUT と 12pt 以上空ける
        b += lens_pill(lcx, zy, "4" if state == "lens" else "1") if pro else zoom_pill(W_ / 2, zy, ["0.5", "1", "2"], "1")
    if pro:
        b += lut_chip(zy, lut)
    b += look_chip(zy, xr=W_ - 16)
    if pro:
        b += info_row(G, "残り 2,418 枚", "水平 0.3°")
    b += mode_row(G["mode"], "写真", cx=W_ / 2, width=W_)
    sh = G["sh"]
    b += thumb(40, sh - 24, uid=uid) + shutter(W_ / 2, sh) + round_btn(W_ - 64, sh, ic_flip(W_ - 64, sh), r=24)
    return b


# ---- ビデオ（S-02 のプロ）----
def ic_eye(cx, cy, c):  # eye（LUT を表示だけに当てている印）
    return (f'<path d="M{cx-9} {cy} q9 -9 18 0 q-9 9 -18 0 Z" fill="none" stroke="{c}" stroke-width="1.8" stroke-linejoin="round"/>'
            f'<circle cx="{cx}" cy="{cy}" r="3" fill="{c}"/>')


def lut_view_chip(cy, name="しずか", x=16):
    """Log で録りながら LUT の色で見ているときの LUT ボタン：白地に黒、左に目の印（表示だけ）。"""
    w = 128
    b = f'<rect x="{x}" y="{cy-17}" width="{w}" height="34" rx="17" fill="{INK}"/>' + ic_eye(x + 22, cy, "#000")
    b += T(x + 38, cy + 5, f"LUT {name}", 13, "#000", 600, bg=INK, font=NUM)
    return b


def log_tag(y, x=16):
    """「表示は LUT・記録は Log」の印（プレビューの左上、数値の帯の下）。録画中も残す。"""
    w = 214
    b = f'<rect x="{x}" y="{y-14}" width="{w}" height="28" rx="14" fill="{PILL}"/>' + ic_eye(x + 20, y, INK)
    b += T(x + 36, y + 5, "表示は LUT・記録は Log", 13, INK, 600, bg=PILL, font=NUM)
    return b


def audio_meter(x0, x1, y):
    """音声のレベル（左右 2 本。-40〜0 dB。-12 dB と -6 dB に目印、0 dB に近づくと右端が黄）。"""
    b = T(x0, y + 4, "音声", 11, DIM, 600, bg=PILL)
    mx0 = x0 + 30
    for k, lv in enumerate((0.62, 0.55)):
        yy = y - 5 + k * 7
        b += f'<rect x="{mx0}" y="{yy}" width="{x1-mx0}" height="4" rx="2" fill="{FAINT}"/>'
        b += f'<rect x="{mx0}" y="{yy}" width="{(x1-mx0)*lv:.1f}" height="4" rx="2" fill="{INK}"/>'
    for db in (0.70, 0.85):
        x = mx0 + (x1 - mx0) * db
        b += f'<line x1="{x:.1f}" y1="{y-8}" x2="{x:.1f}" y2="{y+8}" stroke="{INK}" stroke-opacity="0.5" stroke-width="1"/>'
    return b


def zebra(cx, cy, r, uid):
    """白とびの縞（白くとんだ所だけに斜めの縞。記録には写らない）。"""
    b = f'<defs><clipPath id="zb{uid}"><ellipse cx="{cx}" cy="{cy}" rx="{r}" ry="{r*0.9}"/></clipPath></defs><g clip-path="url(#zb{uid})">'
    for i in range(-12, 13):
        x = cx + i * 7
        b += f'<line x1="{x-r}" y1="{cy+r}" x2="{x+r}" y2="{cy-r}" stroke="#000" stroke-opacity="0.75" stroke-width="2.4"/>'
    return b + '</g>'


def waveform(x, y, w=124, h=72):
    """波形（左右の位置ごとの明るさ）。右寄りの明かりの所だけ上に伸び、いちばん上（白とび）に貼りつく。"""
    b = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{PILL}"/>'
    top, bot = y + 8, y + h - 8
    b += f'<line x1="{x+6}" y1="{top}" x2="{x+w-6}" y2="{top}" stroke="{INK}" stroke-opacity="0.35" stroke-dasharray="2 2"/>'
    for i in range(56):
        t = i / 55
        px = x + 8 + t * (w - 16)
        lamp = math.exp(-((t - 0.8) / 0.07) ** 2)
        base = 0.16 + 0.10 * math.sin(t * 9) ** 2 + 0.18 * math.exp(-((t - 0.5) / 0.2) ** 2)
        lo, hi = base - 0.08, min(1.0, base + 0.1 + 0.95 * lamp)
        b += (f'<line x1="{px:.1f}" y1="{bot - lo*(bot-top):.1f}" x2="{px:.1f}" y2="{bot - hi*(bot-top):.1f}" '
              f'stroke="{INK}" stroke-opacity="0.55" stroke-width="1.6"/>')
    return b


def camera_pro_video(state):
    """S-02 のプロ（iphone-large）。state: angle（シャッター角度の帯と音声のレベル）/ log（Log で録りながら LUT の色で見る）
    / log-lut（LUT の帯：表示だけか記録にもか）/ rec（録画中）/ zebra（白とびの縞と波形）"""
    G = GL
    log = state in ("log", "log-lut", "rec")
    rec = state == "rec"
    b = scene(0, VY, 440, 782, f"pv{state}")
    if log or state == "luton":
        b += lut_tint(0, VY, 440, 782, "しずか")
    b += ic_level(220, 497)
    if state == "zebra":
        b += zebra(352, VY + 0.18 * 782, 34, state)
    fmt = "ProRes Log 4K 30" if log else "4K 60 SDR" if state == "luton" else "4K 24 HDR"
    if rec:
        b += ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600)
        b += f'<rect x="160" y="62" width="120" height="34" rx="17" fill="{REC}"/>'
        b += T(220, 85, "00:03:12", 17, INK, 600, "middle", bg=REC, font=NUM)
        b += round_btn(404, 79, ic_torch(404, 79))
    else:
        b += top_row(fmt, right=("pip", "torch", "gear"))
    ang = "180°"
    cells = [("ISO", "400", False, False), ("角度", ang, state == "angle", state == "angle"),
             ("WB", "5600K", True, False), ("EV", "+0.3" if state == "zebra" else "±0.0", state == "zebra", False),
             ("ピント", "自動", False, False)]
    b += pro_band_g(G, VY, cells, toggle=not rec)
    if log:
        b += log_tag(VY + 80)
    if state == "zebra":
        b += waveform(16, VY + 64)   # 明かり（白とびの縞）を隠さないよう左上に
    zy = 670
    if state == "angle":
        b += ctrl_a(G, "angle", zy=zy)
    elif state == "log-lut":
        y = zy - 38 - 150
        top = y - 100
        b += f'<rect x="12" y="{top}" width="416" height="250" rx="24" fill="{PILL}"/>'
        b += T(32, top + 26, "LUT の当て方", 13, DIM, 600, bg=PILL)
        b += f'<rect x="28" y="{top+38}" width="384" height="36" rx="18" fill="{SURF}"/>'
        b += f'<rect x="31" y="{top+41}" width="189" height="30" rx="15" fill="{INK}"/>'
        b += T(125.5, top + 61, "表示だけ", 13, "#000", 700, "middle", bg=INK)
        b += T(314.5, top + 61, "記録にも当てる", 13, INK, 600, "middle", bg=SURF)
        b += T(32, top + 94, "記録は Log のまま。色は編集で決めます", 13, DIM, 500, bg=PILL)
        b += lut_picker(y)
    if not rec:
        if state not in ("angle", "log-lut"):
            # Log のあいだ・LUT を当てているあいだは LUT ボタンが広いので右へずらす
            b += lens_pill(262 if log else 232 if state == "luton" else 220, zy, "1")
        b += lut_view_chip(zy) if log else lut_chip(zy, "しずか" if state == "luton" else None)
        if not log:   # 写りは 8 ビットの SDR に書き直すので、ProRes と Log のあいだは出さない
            b += look_chip(zy, xr=424)
    # 下の情報の行（カプセル）：残り時間・音声のレベル・水平
    b += f'<rect x="16" y="710" width="408" height="28" rx="14" fill="{PILL}"/>'
    b += T(28, 730, "残り 38 分" if log else "残り 1 時間 52 分", 13, INK, 600, bg=PILL, font=NUM)
    b += audio_meter(148 if not log else 120, 330, 725)
    b += T(412, 730, "水平 0.3°", 13, DIM, 500, "end", bg=PILL, font=NUM)
    if not rec:
        b += mode_row(768, "ビデオ", bg=PILL)
        b += thumb(40, 836 - 24, uid=f"pv{state}") + shutter(220, 836, "video") + round_btn(376, 836, ic_flip(376, 836), r=24)
    else:
        b += f'<circle cx="64" cy="836" r="26" fill="{SURF}"/><circle cx="64" cy="836" r="16" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        b += shutter(220, 836, "stop")
    return b


# ---- iPhone Duo の内側（横）----
def duo_inner_pro(folded=False):
    """内側・横のプロ（案 A）。数値の帯はプレビューの上端、操作の帯はプレビューの下の行の上（iPhone と同じ決まり）。"""
    w, h = 951, 669
    if not folded:
        G = dict(W=832, PY=22, PH=624)
        b = scene(10, 22, 832, 624, "dipa") + guide_lines("thirds", 10, 22, 832, 624) + ic_level(426, 334, 90)
        b += f'<rect x="22" y="31" width="96" height="34" rx="17" fill="{PILL}"/>'
        b += ic_silent(34, 39) + T(62, 54, "無音", 15, INK, 600, bg=PILL)
        b += chip(396, 48, "HEIF 48MP", fill=PILL) + chip(486, 48, "4:3", fill=PILL, w=56)
        b += f'<g transform="translate(10 0)">{pro_band_g(dict(W=520), 72, cells_a("ss"))}</g>'
        b += ctrl_a(G, "ss", zy=600, x0=218, x1=634)
        b += lut_chip(600, x=26) + look_chip(600, xr=826)
        b += side_column(898, 60, 640)
        return doc(w, h, GROUND, b, "iPhone Duo 内側 横 S-01 プロ（案 A）", home=False)
    b = scene(14, 162, 448, 336, "difpa") + guide_lines("thirds", 14, 162, 448, 336) + ic_level(238, 330)
    b += ic_silent(24, 117) + T(52, 132, "無音", 15, INK, 600)
    b += chip(300, 126, "HEIF 48MP") + chip(394, 126, "4:3", w=56)
    b += f'<g transform="translate(6 0)">{pro_band_g(dict(W=452), 162, cells_a("ss"))}</g>'
    # 半分折り：操作の帯は操作の側（右半分）の、上のボタンとモードの列のあいだに出す。プレビューを隠さない
    b += ctrl_a(dict(W=951), "ss", zy=110 + 146 + 38, x0=500, x1=938)
    b += lut_chip(560, x=30) + look_chip(560, xr=446)
    b += f'<line x1="475.5" y1="0" x2="475.5" y2="{h}" stroke="{FAINT}" stroke-dasharray="4 6"/>'
    rx = 489
    b += round_btn(rx + 40, 60, ic_gear(rx + 40, 60)) + round_btn(rx + 90, 60, ic_torch(rx + 90, 60)) + round_btn(rx + 140, 60, ic_timer(rx + 140, 59))
    b += (T(rx + 120, 330, "ポートレート", 15, DIM, 500, "middle") + T(rx + 230, 330, "写真", 15, INK, 700, "middle")
          + T(rx + 320, 330, "ビデオ", 15, DIM, 500, "middle") + f'<circle cx="{rx+230}" cy="342" r="2.5" fill="{INK}"/>')
    b += thumb(rx + 60, 456, s=48, uid="dfopa") + shutter(rx + 230, 480, r=44) + round_btn(rx + 400, 480, ic_flip(rx + 400, 480), r=24)
    return doc(w, h, GROUND, b, "iPhone Duo 内側 横 半分折り S-01 プロ（案 A）", home=False)


# ---- 設定（S-07）に足す行 ----
PRO_SETTINGS = [
    ("撮影", [("撮り方", "プロ", "menu"), ("写真の解像度", "48MP", "menu"), ("写り", "16 種類", "chev"), ("LUT", "7 個", "chev"),
              ("数値を表示", False, "tog"), ("構図の線", "三分割", "chev"), ("水準器", True, "tog")],
     ["LUT はプロのときだけ使えます。「数値を表示」は", "おまかせのときだけ効きます（プロでは常に出ます）。"]),
    ("プロの表示", [("ピントの縁取りの色", "黄", "menu"), ("白とびの縞を出す明るさ", "95%", "menu"),
                ("ビデオの明るさの表示", "波形", "menu"), ("カメラコントロール", "明るさの補正", "menu")],
     ["どれもプレビューに重ねるだけで、写真とビデオには写りません。", "カメラコントロールは、なぞって値を変えます（対応機種）。"]),
]


def settings_pro(mode, ax5=False):
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_xmark(40, 84, p["LABEL"]), p)
    b += T(220, 90, "設定", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    arrows = lambda x, yy, s=1.0: (f'<path d="M{x} {yy-4*s} l{5*s} {-5*s} l{5*s} {5*s} M{x} {yy+4*s} l{5*s} {5*s} l{5*s} {-5*s}" fill="none" '
                                   f'stroke="{p["SUB"]}" stroke-width="{1.8*s}" stroke-linecap="round" stroke-linejoin="round"/>')
    if ax5:
        # 最大の文字サイズ。「プロの表示」まで送った位置。名前は折り返し、値は次の行（省かない）
        y = 128
        b += T(24, y + 18, "プロの表示", 13, p["SUB"], 600, bg=p["BG"])
        b += f'<rect x="16" y="{y+30}" width="408" height="{956-y-30}" rx="14" fill="{p["CELL"]}"/>'
        yy = y + 100
        for k, (lines, val) in enumerate(((["ピントの", "縁取りの色"], "黄"), (["白とびの縞を", "出す明るさ"], "95%"),
                                          (["ビデオの", "明るさの表示"], "波形"))):
            if k:
                b += f'<line x1="32" y1="{yy-52}" x2="424" y2="{yy-52}" stroke="{p["SEP"]}"/>'
            for j, ln in enumerate(lines):
                b += T(32, yy + j * 64, ln, 53, p["LABEL"], 400, bg=p["CELL"])
            vy = yy + len(lines) * 64
            b += T(32, vy, val, 53, p["SUB"], 400, bg=p["CELL"], font=NUM)
            b += arrows(32 + sum(36 if ch.isascii() else 53 for ch in val) + 20, vy - 18, 1.6)
            yy = vy + 116
            if yy > 900:
                break
        return b
    y = 128
    for title, rows, foot in PRO_SETTINGS:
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
            elif kind == "menu":
                b += T(382, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM) + arrows(392, ry + 26)
            else:
                b += T(388, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
                b += f'<path d="M400 {ry+20} l6 6 l-6 6" fill="none" stroke="{p["SUB"]}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
        y += len(rows) * 52
        for k, ln in enumerate(foot):
            b += T(32, y + 22 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
        y += 12 + 18 * len(foot) + 14
    return b


# ============================================================
# まとめの画像（design/overview/）。PNG を書き出したあとで `python3 design/build.py overview`
# ============================================================
OPT_TEXT = {
    "a": ("案 A（決定）　左上・下の帯", ["切り替え：プレビューの左上（数値の帯の左端）。",
                                    "操作の帯：LUT・写りの帯と同じ形で、ボタンの行の上。",
                                    "よい点：いまの形のまま。親指が届く。無音の字を残せる。",
                                    "気になる点：表示の帯はプレビューの下半分を隠す。"]),
    "b": ("案 B　上の行・垂れる帯", ["切り替え：上の行。「無音」の字を外して記号だけに。",
                                "操作の帯：押した値の下に細く垂れる。",
                                "よい点：プレビューの下側と猫の顔が見えたまま。",
                                "気になる点：無音の印が弱まる。帯が親指から遠い。"]),
    "c": ("案 C　モードの列・目盛り", ["切り替え：モードの列の左端。",
                                  "操作の帯：モードの列の場所に収まる横長の目盛り。",
                                  "よい点：目盛りがいちばん大きく、親指のすぐ上。",
                                  "気になる点：開くとモードと LUT が隠れる。モードと紛れる。"]),
}


def overview():
    import base64
    import cairosvg
    from PIL import Image
    OV = ROOT / "overview"
    MOCKS = OUT
    FT = FONT

    def img(name, x, y, w):
        pth = MOCKS / f"{name}.png"
        im = Image.open(pth)
        h = w * im.size[1] / im.size[0]
        data = base64.b64encode(pth.read_bytes()).decode()
        return f'<image x="{x}" y="{y}" width="{w}" height="{h:.1f}" href="data:image/png;base64,{data}"/>', h

    def text(x, y, s, size, fill="#000", weight=400):
        return (f'<text x="{x}" y="{y}" font-family="{FT}" font-size="{size}" font-weight="{weight}" fill="{fill}">'
                f'{escape(s)}</text>')

    def sheet(fname, title, rows, cols, captions, colhead=None, rec=None, sw=520):
        gap, mx = 48, 48
        W_ = mx * 2 + cols * sw + (cols - 1) * gap
        y = 110
        body = text(mx, 74, title, 40, "#000", 700)
        if colhead:
            for c, (h, lines) in enumerate(colhead):
                x = mx + c * (sw + gap)
                body += text(x, y + 30, h, 28, "#0062CC" if rec == c else "#000", 700)
                for k, ln in enumerate(lines):
                    body += text(x, y + 66 + k * 28, ln, 19, "#3C3C43")
            y += 66 + 28 * 4 + 20
        for r, names in enumerate(rows):
            hmax = 0
            for c, n in enumerate(names):
                x = mx + c * (sw + gap)
                im, h = img(n, x, y, sw)
                if rec == c:
                    body += f'<rect x="{x-6}" y="{y-6}" width="{sw+12}" height="{h+12:.1f}" fill="#0062CC"/>'
                body += im
                hmax = max(hmax, h)
                body += text(x, y + h + 34, captions[r][c][0], 22, "#000", 600)
                body += text(x, y + h + 62, n, 18, "#6C6C70")
            y += hmax + 100
        H_ = y + 10
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W_}" height="{H_:.0f}" viewBox="0 0 {W_} {H_:.0f}">'
               f'<rect width="100%" height="100%" fill="#F2F2F7"/>{body}</svg>')
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OV / fname))
        print("overview", fname)

    heads = [OPT_TEXT[o] for o in "abc"]
    st_cap = {"off": "おまかせ（プロのオフ）", "": "プロのオン（値を押せる。WB は手動）",
              "ss": "操作の帯（シャッター速度を手動に）", "view": "表示の帯（確認の表示・線・枠）"}
    for fname, sts in (("pro-options-1.png", ["off", ""]), ("pro-options-2.png", ["ss", "view"])):
        rows = [[f"iphone-large-S-01-pro-{o}{'-' + s if s else ''}" for o in "abc"] for s in sts]
        caps = [[(st_cap[s],)] * 3 for s in sts]
        sheet(fname, "プロの見本 3 案（比べた記録。2026-12-11 に案 A に決定）" + ("　1/2" if fname.endswith("1.png") else "　2/2"),
              rows, 3, caps, colhead=heads, rec=0)

    # 案 A の続き：画面の大きさのまま（1pt＝1px）並べる。iPhone の大きさの違いもそのまま見える
    def sheet_a(fname, title, lead, rows):
        gap, mx = 40, 48
        y = 110
        body = text(mx, 74, title, 40, "#000", 700)
        for k, ln in enumerate(lead):
            body += text(mx, y + 24 + k * 28, ln, 19, "#3C3C43")
        y += 28 * len(lead) + 40
        wmax = 0
        for row in rows:
            x, hmax = mx, 0
            for name, cap in row:
                w_ = next(v for k_, v in (("iphone-duo-inner-landscape", 951), ("iphone-small", 393), ("iphone-large", 440),
                                          ("watch-ultra", 211))
                          if name.startswith(k_))   # 画面の幅（pt）。1pt＝1px で並べる
                im_svg, h = img(name, x, y, w_)
                body += f'<rect x="{x-1}" y="{y-1}" width="{w_+2}" height="{h+2:.1f}" fill="#C6C6C8"/>' + im_svg
                for j, ln in enumerate(cap.split("\n")):
                    body += text(x, y + h + 32 + j * 26, ln, 20 if j == 0 else 17, "#000" if j == 0 else "#6C6C70", 600 if j == 0 else 400)
                body += text(x, y + h + 32 + 26 * len(cap.split("\n")), name, 15, "#8E8E93")
                x += w_ + gap
                hmax = max(hmax, h)
            wmax = max(wmax, x - gap + mx)
            y += hmax + 120
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{wmax}" height="{y:.0f}" viewBox="0 0 {wmax} {y:.0f}">'
               f'<rect width="100%" height="100%" fill="#F2F2F7"/>{body}</svg>')
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OV / fname), scale=1.5)   # 文字が読める大きさに
        print("overview", fname)

    L = "iphone-large-S-01-pro-a"
    sheet_a("pro-a-detail-1.png", "プロ 案 A：写真（しずかカメラ・2026-12-11）", [
        "おまかせ：左上に「プロ」だけ。LUT は出さない（写りは右下に残す）。プロ：数値の帯の値を押すと、ボタンの行の上に操作の帯（LUT・写りの帯と同じ形）。",
        "帯を開いているあいだはレンズのカプセルを隠し、LUT と写りは残す。手動の値は白地に黒、開いている値は白い輪。"], [
        [(L + "-off", "おまかせ\nLUT なし・写りあり"), (L, "プロ\nレンズは超広角・広角・望遠"), (L + "-lens", "レンズを替えた\nピントは自動に戻る"),
         (L + "-ss", "シャッター速度\n合成が効かないことを 1 行で"), (L + "-view", "表示の帯\n分布は左上に小さく")],
        [(L + "-iso", "ISO\n片方だけ手動（SS は自動）"), (L + "-wb", "ホワイトバランス\nプリセット・いまの色で固定・2 本の目盛り"),
         (L + "-focus", "ピント\n動かすあいだ 3 倍に拡大＋縁取り"), (L + "-ev", "EV（自動のとき）\n明るさの補正"),
         (L + "-meter", "EV（SS と ISO が手動）\n露出計（測った明るさとのずれ）")]])
    V = "iphone-large-S-02-pro-a"
    sheet_a("pro-a-detail-2.png", "プロ 案 A：ビデオ（しずかカメラ・2026-12-11）", [
        "シャッターは角度で出す（180° ＝ 1/48 秒・24fps）。下の情報の行に音声のレベル（左右 2 本）。",
        "Log で録りながら LUT の色で見る：LUT ボタンに目の印、プレビューの左上に「表示は LUT・記録は Log」。録画中は切り替え・レンズ・記録形式を隠す。"], [
        [(V, "シャッター角度の帯\n音声のレベル"), (V + "-log", "Log＋LUT の色で見る\n記録は Log のまま"),
         (V + "-log-lut", "LUT の帯（Log のとき）\n表示だけ／記録にも当てる"), (V + "-rec", "録画中\n値は変えられる。印は残す"),
         (V + "-zebra", "白とびの縞と波形\n波形は左上")]])
    sheet_a("pro-a-detail-3.png", "プロ 案 A：設定・狭い画面・iPhone Duo（しずかカメラ・2026-12-11）", [
        "設定（S-07）：撮影の先頭に「撮り方」、「グリッド」は「構図の線」に。「プロの表示」の節に縁取りの色・縞の明るさ・分布か波形か・カメラコントロール。",
        "狭い画面（393pt）は「表示」を記号だけに。Duo の半分折りは、操作の帯を操作の側（右半分）に出してプレビューを隠さない。"], [
        [("iphone-large-S-07-pro-light", "設定（ライト）"), ("iphone-large-S-07-pro-dark", "設定（ダーク）"),
         ("iphone-large-S-07-pro-ax5-light", "最大文字（AX5）\n名前は折り返し、値は次の行"), ("iphone-small-S-01-pro-a", "狭い画面（393×852）\n「表示」は記号"),
         ("iphone-small-S-01-pro-a-wb", "狭い画面\nいちばん高い帯（WB）も収まる")],
        [("iphone-duo-inner-landscape-S-01-pro-a", "Duo 内側・開いた\n帯はプレビューの下寄りの中央"),
         ("iphone-duo-inner-landscape-S-01-pro-a-folded", "Duo 内側・半分折り\n操作の帯は右半分（操作の側）")]])
    # F33〜F36 プロの追加（docs/06 §3.5・design-spec §10）。1pt＝1px で並べる
    X, XV = "iphone-large-S-01-pro-x", "iphone-large-S-02-pro-x"
    sheet_a("pro-extra-1.png", "プロの追加 F33 撮影の基本（しずかカメラ・2026-12-11）", [
        "記録形式のシートにフレームレートの細かい選択・ProRes の種類・H.264・ビットレート・手ぶれ補正・ちらつき防止。明るさの補正は ±3。",
        "タイムラプスはモードの列に。録画中の右下に「画面を暗くする」。割り当てたボタン（右の縦の 3 つ）で撮る向きを固定すると、左上に印。"], [
        [("iphone-large-S-03-video-pro", "記録形式（上）\nフレームレート・ProRes の種類・伸ばし"),
         ("iphone-large-S-03-video-pro-more", "記録形式（下へ送った）\nビットレート・手ぶれ補正・ちらつき防止"),
         (X + "-ev3", "明るさの補正 ±3\n露出計と同じ幅"), ("iphone-large-S-02-timelapse", "タイムラプス\n間隔と長さ、できあがりの長さ")],
        [("iphone-large-S-02-timelapse-rec", "タイムラプス撮影中\nコマ数・できあがり・あと何分"),
         (XV, "撮る向きの固定\n左上に印。ボタンも白地に黒"), (XV + "-dim", "録画中に画面を暗くした\n触れると戻る")]])
    sheet_a("pro-extra-2.png", "プロの追加 F34 確認の道具（しずかカメラ・2026-12-11）", [
        "偽色は割り当てたボタンか表示の帯で出す。色の意味はプレビューの上に 1 行（色だけにせず言葉を添える）。RGB の分布は色ごとの白とびの印つき。",
        "構図の線の色と濃さは設定、セーフエリアの % は表示の帯の「枠」の右で替える。ピント送りはピントの帯の下に 3 つの位置と移す時間。"], [
        [(XV + "-false", "偽色\n凡例は 1 行"), (X + "-rgb", "RGB の明るさの分布\nR だけ白とびの印"),
         (XV + "-safe", "セーフエリア 90%\n線は緑・60%（設定）"), (XV + "-rack", "ピント送り\n1〜3 の位置・2 秒で移す")]])
    sheet_a("pro-extra-3.png", "プロの追加 F35 音と記録の情報（しずかカメラ・2026-12-11）", [
        "音の設定は記録形式のシートの「音」から。音声のレベルを押すと音声の帯（VU のメーター・外部マイクの入力の大きさ・イヤホンで聞いている印）。",
        "タイムコードは数値の帯の下の右、録画中は赤。スレートは左の「シーン 12・テイク 3」から。ファイル名・保存先・プロキシは設定（pro-extra-5）。"], [
        [("iphone-large-S-03-audio", "音\n形式・チャンネル・サンプルレート・メーター"), (XV + "-audio", "音声の帯\nVU と入力の大きさ"),
         (XV + "-tc", "タイムコードとスレート\nメーターは PPM の形"), (XV + "-tc-rec", "録画中\nタイムコードは赤")],
        [("iphone-large-S-03-slate", "スレート\n直前のテイクに良いテイクの印"), ("iphone-large-S-03-slate-kb", "スレート（入力中）\n入れている行はキーボードの上")]])
    sheet_a("pro-extra-4.png", "プロの追加 F36 特殊なもの（しずかカメラ・2026-12-11）", [
        "伸ばして表示は横に持った形（画だけ回し、文字は回さない）。全面 4:3 は 9:16 と 16:9 の切り出しの目安つき。絞りは対応機種だけ数値の帯に増える。",
        "プリセットは記録形式のシートの右上から。Apple Watch は iPhone のしずかカメラが開いているあいだだけ、端末どうしの通信で動く。"], [
        [(XV + "-anam", "伸ばして表示 1.33×\n記録は伸ばさない"), (XV + "-opengate", "全面 4:3\n切り出しの目安"),
         (X + "-aperture", "可変絞り（対応機種）\n数値の帯は 6 つ"), (XV + "-hdmi", "外のモニター\nつないでいるあいだの印")],
        [("iphone-large-S-03-preset", "プリセット\n選ぶと全部をその値に"), ("iphone-large-S-03-preset-save", "プリセットを保存\n名前を入れる"),
         ("watch-ultra-W-01", "Apple Watch\n待機"), ("watch-ultra-W-01-rec", "Apple Watch\n録画中"),
         ("watch-ultra-W-01-off", "Apple Watch\nつながっていない")]])
    sheet_a("pro-extra-5.png", "プロの追加：設定（S-07）に足す行（しずかカメラ・2026-12-11）", [
        "ビデオの記録（ファイル名の付け方・保存先・プロキシ・タイムコード・スレート）、構図の線の色と濃さ、RGB の分布と偽色の凡例。",
        "割り当てるボタン 3 つ、外のモニター、Apple Watch。最大文字では名前を折り返し、値は次の行に（省かない）。"], [
        [("iphone-large-S-07-pro-x-light", "設定（ライト）\nビデオの記録・構図の線・確認の表示"), ("iphone-large-S-07-pro-x-dark", "設定（ダーク）"),
         ("iphone-large-S-07-pro-x-more-light", "設定（下へ送った・ライト）\nボタン・外のモニター・Apple Watch"),
         ("iphone-large-S-07-pro-x-more-dark", "設定（下へ送った・ダーク）"),
         ("iphone-large-S-07-pro-x-ax5-light", "最大文字（AX5・ライト）"), ("iphone-large-S-07-pro-x-ax5-dark", "最大文字（AX5・ダーク）")]])
    # 確認用の一覧（暗い地に並べる。2026-12-11、LUT はプロのときだけの形に作り直した）
    def dark_grid(fname, rows, w=330, gap=16, mx=16, overlay=None):
        y, body, wmax = 16, "", 0
        for row in rows:
            x, hmax = mx, 0
            for name, cap in row:
                im, h = img(name, x, y, w)
                body += im
                if overlay:
                    body += overlay(name, x, y, w / 440)
                if cap:
                    body += (f'<text x="{x}" y="{y+h+42:.1f}" font-family="{FT}" font-size="24" font-weight="400" '
                             f'fill="#F2F2F7">{escape(cap)}</text>')
                x += w + gap
                hmax = max(hmax, h)
            wmax = max(wmax, x - gap + mx)
            y += hmax + (70 if any(c for _, c in row) else gap)
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{wmax:.0f}" height="{y:.0f}" viewBox="0 0 {wmax:.0f} {y:.0f}">'
               f'<rect width="100%" height="100%" fill="#2C2C2E"/>{body}</svg>')
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OV / fname))
        print("overview", fname)

    M = "iphone-large-"
    dark_grid("1-camera.png", [
        [(M + "S-01", "写真（おまかせ）"), (M + "S-01-r45", "縦横比 4:5"), (M + "S-01-lut", "LUT を選ぶ（プロ）"), (M + "S-01-hud", "数値の帯オン")],
        [(M + "S-02", "ビデオ（おまかせ）"), (M + "S-02-rec", "録画中"), (M + "S-02-dual", "前後同時"), (M + "S-02-warn", "注意（空き容量）")]])
    dark_grid("2-screens.png", [
        [(M + "S-03-photo", "記録形式"), (M + "S-04", "書類"), (M + "S-06-light", "ビューア"), (M + "S-07-dark", "設定")],
        [(M + "S-09-dark", "LUT の管理"), (M + "S-08-light", "初回案内"), (M + "S-01-noperm", "カメラの許可なし"), (M + "S-01-ax5", "最大文字")]])

    def duo_row():   # 高さをそろえて並べる
        names = ["iphone-duo-outer-S-01", "iphone-duo-inner-landscape-S-01-folded", "ipad-landscape-S-01"]
        H0, x, body = 700, 16, ""
        for n in names:
            im = Image.open(MOCKS / f"{n}.png")
            w_ = H0 * im.size[0] / im.size[1]
            body += img(n, x, 16, w_)[0]
            x += w_ + 16
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{x:.0f}" height="{H0+32}" viewBox="0 0 {x:.0f} {H0+32}">'
               f'<rect width="100%" height="100%" fill="#2C2C2E"/>{body}</svg>')
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OV / "3-duo-ipad.png"))
        print("overview", "3-duo-ipad.png")
    duo_row()

    # F18 SNS の目安（ビデオのプレビューに重ねる）。見本は製品名を書かない決まりなので A・B・C
    SNS = {"A": [(48, 203), (391, 203), (391, 448), (317, 448), (317, 619), (48, 619)],
           "B": [(19, 223), (361, 223), (361, 614), (19, 614)],
           "C": [(26, 215), (413, 215), (413, 614), (26, 614)]}
    order = iter("ABC")

    def sns(name, x, y, k):
        key = next(order)
        pts = " ".join(f"{x+px*k:.1f},{y+py*k:.1f}" for px, py in SNS[key])
        x0, y0 = SNS[key][0]
        return (f'<polygon points="{pts}" fill="none" stroke="#FFFFFF" stroke-opacity="0.85" stroke-width="1"/>'
                f'<text x="{x+(x0+7)*k:.1f}" y="{y+(y0-4)*k:.1f}" font-family="{FT}" font-size="{11*k:.1f}" fill="#FFFFFF">'
                f'SNS の目安 {key}</text>')
    dark_grid("4-sns-safezone.png", [[(M + "S-02", None)] * 3], w=440, gap=10, mx=0, overlay=sns)

    sheet("f20-overview.png", "F20 年代の写り（2026-12-11 承認済み）",
          [[M + "S-01-era", M + "S-01-era-heisei", M + "S-01-era-heisei-on"]], 3,
          [[("本体の帯に「年代」の並び（80年代風・日付オフ）",), ("平成デジカメ風・日付オン（帯を開いた）",),
            ("同じ選び方で帯を閉じた（HEIF 3MP）",)]], sw=554)
    sheet("f32-guides.png", "F32 構図の線と枠（しずかカメラ・2026-12-11）",
          [["iphone-large-S-01-guide-golden", "iphone-large-S-01-guide-spiral", "iphone-large-S-01-guide-radial", "iphone-large-S-01-guide-r45"],
           ["iphone-large-S-12-light", "iphone-large-S-12-frames-dark", "iphone-large-S-12-ax5-light", "iphone-large-S-12-dark"]],
          4, [[("黄金比＋枠 1:1",), ("らせん＋枠 2.39:1",), ("放射＋内側の枠",), ("縦横比 4:5：線は切り抜きの内側",)],
              [("S-12 線の一覧（らせん・向き）",), ("S-12 枠と SNS の目安（ダーク）",), ("S-12 最大文字（AX5）",), ("S-12 線の一覧（ダーク）",)]],
          sw=440)


# ============================================================
# F33〜F36 プロの追加（docs/06 §3.5。2026-12-11 夜に利用者が 4 つとも選んだ）。案 A の形にそろえる
# - 帯は LUT・写りの帯と同じカード（ボタンの行の上）。手動・オンは白地に黒。色は白・灰・黒
#   （例外：偽色・RGB の分布・構図の線の色は、色そのものが情報なので色を使う）
# - アプリの画面には他社の名前を出さない。見本のスレートの作品名などは架空
# ============================================================
FALSE_COLORS = [("#7B3FC4", "黒つぶれ"), ("#2F6FE0", "暗い"), ("#3BB273", "18% の灰"),
                ("#E58BC0", "肌"), ("#F2D03B", "明るい"), ("#E5322D", "白とび")]
GRID_GREEN = "#30D158"   # 構図の線の色の見本（設定で 白・黒・赤・緑・青 から選ぶ）
TL_STOPS = ["2 秒", "3 秒", "5 秒", "10 秒", "15 秒", "30 秒", "1 分", "2 分", "5 分", "10 分"]
F_STOPS = ["F1.4", "F1.6", "F1.8", "F2", "F2.2", "F2.5", "F2.8", "F3.2", "F3.5", "F4"]
EV3_STOPS = [("+" if v > 0 else "−" if v < 0 else "") + (f"{abs(v)/3:.1f}".rstrip("0").rstrip(".") if v % 3 else str(abs(v) // 3))
             for v in range(-9, 10)]
GAIN_STOPS = [("+" if v > 0 else "−" if v < 0 else "") + str(abs(v)) for v in range(-12, 13)]


def tw(s, size):
    """文字の幅の目安（英数字 0.58・空白 0.3・かな漢字 1.0）。"""
    return sum(size * (0.3 if c == " " else 0.58 if c.isascii() else 1.0) for c in s)


def chip_auto(x, cy, text, on=False, size=13, pad=24, fill=PILL, anchor="start"):
    """文字の幅に合わせたカプセル。anchor=end なら x は右端。"""
    w = tw(text, size) + pad
    x0 = x - w if anchor == "end" else x
    return chip(x0 + w / 2, cy, text, fill=INK if on else fill, size=size, w=w, fg="#000" if on else INK), w


def ic_lockrot(cx, cy, c=INK):  # lock.rotation（回る矢印の中に錠）
    return (f'<path d="M{cx+7} {cy-6} a9 9 0 1 0 2 7" fill="none" stroke="{c}" stroke-width="1.8" stroke-linecap="round"/>'
            f'<path d="M{cx+9} {cy-10} v5 h-5" fill="none" stroke="{c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<rect x="{cx-3.5}" y="{cy-1}" width="7" height="6" rx="1.2" fill="{c}"/>'
            f'<path d="M{cx-2} {cy-1} v-2 a2 2 0 0 1 4 0 v2" fill="none" stroke="{c}" stroke-width="1.4"/>')


def ic_moon(cx, cy, c=INK):  # moon.fill（録画中に画面を暗くする）
    return (f'<path d="M{cx+3} {cy-9} a9 9 0 1 0 6 13 a7 7 0 0 1 -6 -13 Z" fill="{c}"/>')


def ic_display(cx, cy, c=INK):  # display（外のモニター）
    return (f'<rect x="{cx-9}" y="{cy-7}" width="18" height="12" rx="2" fill="none" stroke="{c}" stroke-width="1.7"/>'
            f'<path d="M{cx-4} {cy+9} h8 M{cx} {cy+5} v4" stroke="{c}" stroke-width="1.7" stroke-linecap="round"/>')


def ic_slate(cx, cy, c=INK):  # movieclapper（スレート）
    return (f'<rect x="{cx-9}" y="{cy-3}" width="18" height="11" rx="2" fill="none" stroke="{c}" stroke-width="1.7"/>'
            f'<path d="M{cx-9} {cy-4} l17 -5 l1 3 l-17 5 Z" fill="{c}"/>')


def ic_star(cx, cy, c=INK, r=8, fill=True):  # star.fill / star
    pts = []
    for i in range(10):
        a = math.radians(-90 + i * 36)
        rr = r if i % 2 == 0 else r * 0.45
        pts.append(f"{cx + rr*math.cos(a):.1f},{cy + rr*math.sin(a):.1f}")
    f = c if fill else "none"
    return f'<polygon points="{" ".join(pts)}" fill="{f}" stroke="{c}" stroke-width="1.4" stroke-linejoin="round"/>'


def ic_phones(cx, cy, c=INK):  # headphones（イヤホンで聞いている）
    return (f'<path d="M{cx-8} {cy+3} v-3 a8 8 0 0 1 16 0 v3" fill="none" stroke="{c}" stroke-width="1.8"/>'
            f'<rect x="{cx-9}" y="{cy+1}" width="4" height="7" rx="1.5" fill="{c}"/><rect x="{cx+5}" y="{cy+1}" width="4" height="7" rx="1.5" fill="{c}"/>')


def tag(x, cy, text, icon=None, fill=PILL, fg=INK, anchor="start", size=13):
    """プレビューの左上（数値の帯の下）に出す小さな印。icon は (関数) で左に記号。"""
    w = tw(text, size) + (44 if icon else 24)
    x0 = x - w if anchor == "end" else x
    b = f'<rect x="{x0:.1f}" y="{cy-14}" width="{w:.1f}" height="28" rx="14" fill="{fill}"/>'
    if icon:
        b += icon(x0 + 20, cy, fg)
    b += T(round(x0 + (36 if icon else 12), 1), cy + 5, text, size, fg, 600, bg=fill, font=NUM)
    return b, w


def assign_buttons(on=(), xr=424, ybot=618, step=44):
    """好きな機能を割り当てる 3 つのボタン（プロのとき。プレビューの右の端、写りの上に縦に並べる）。
    見本の割り当て：1 偽色・2 白とびの縞・3 撮る向きの固定。オンは白地に黒。"""
    b = ""
    for i, lab in enumerate(("偽色", "白とび", "向き固定")):
        s, _ = chip_auto(xr, ybot - (2 - i) * step, lab, on=lab in on, anchor="end")
        b += s
    return b


def info_capsule(y, left, meter="vu", right="水平 0.3°", lv=(0.62, 0.55)):
    """プレビューの下の情報の行（カプセル）。残り・音声のレベル・水平。meter: vu / ppm / None"""
    b = f'<rect x="16" y="{y}" width="408" height="28" rx="14" fill="{PILL}"/>'
    b += T(28, y + 20, left, 13, INK, 600, bg=PILL, font=NUM)
    lx = 28 + tw(left, 13) + 14
    if meter:
        b += T(lx, y + 19, "音声", 11, DIM, 600, bg=PILL)
        mx0, mx1 = lx + 30, 330
        for k, l in enumerate(lv):
            yy = y + 9 + k * 7
            if meter == "ppm":   # 細かい区切りの棒と、少しのあいだ残る山の印（PPM）
                n = 22
                for j in range(n):
                    sx = mx0 + (mx1 - mx0) * j / n
                    lit = j / n < l
                    b += f'<rect x="{sx:.1f}" y="{yy}" width="{(mx1-mx0)/n-1.6:.1f}" height="4" fill="{INK if lit else FAINT}"/>'
                px = mx0 + (mx1 - mx0) * (l + 0.12)
                b += f'<rect x="{px:.1f}" y="{yy}" width="2" height="4" fill="{INK}"/>'
            else:
                b += f'<rect x="{mx0}" y="{yy}" width="{mx1-mx0}" height="4" rx="2" fill="{FAINT}"/>'
                b += f'<rect x="{mx0}" y="{yy}" width="{(mx1-mx0)*l:.1f}" height="4" rx="2" fill="{INK}"/>'
        for db in (0.70, 0.85):
            x = mx0 + (mx1 - mx0) * db
            b += f'<line x1="{x:.1f}" y1="{y+6}" x2="{x:.1f}" y2="{y+22}" stroke="{INK}" stroke-opacity="0.5" stroke-width="1"/>'
    b += T(412, y + 20, right, 13, DIM, 500, "end", bg=PILL, font=NUM)
    return b


def cells_v(**over):
    """ビデオの数値の帯（見出し, 値, 手動か, 帯を開いているか）。"""
    c = {"ISO": ("400", False, False), "角度": ("180°", False, False), "WB": ("5600K", True, False),
         "EV": ("±0.0", False, False), "ピント": ("自動", False, False)}
    c.update(over)
    return [(k, *c[k]) for k in ("ISO", "角度", "WB", "EV", "ピント")]


def false_scene(x, y, w, h, uid):
    """偽色を重ねたプレビュー（scene と同じ形を、明るさの段ごとの色で塗った近似）。
    実装では明るさを段に分けて色を当てる（Core Image。記録には写らない）。"""
    cx, cy = x + w * 0.52, y + h * 0.63
    P, B, G, K, Y, R = (c for c, _ in FALSE_COLORS)
    return f'''<defs><clipPath id="fc{uid}"><rect x="{x}" y="{y}" width="{w}" height="{h}"/></clipPath>
<linearGradient id="fw{uid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4A4A4A"/><stop offset="0.6" stop-color="#2E2E2E"/><stop offset="1" stop-color="#1E1E1E"/></linearGradient></defs>
<g clip-path="url(#fc{uid})">
  <rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#fw{uid})"/>
  <path d="M{x} {y + h*0.30} C {x + w*0.18} {y + h*0.34}, {x + w*0.30} {y + h*0.50}, {x + w*0.22} {y + h*0.70} L {x} {y + h*0.72} Z" fill="{B}" fill-opacity="0.8"/>
  <ellipse cx="{x + w*0.80}" cy="{y + h*0.18}" rx="{w*0.34}" ry="{w*0.30}" fill="#6A6A6A"/>
  <circle cx="{x + w*0.80}" cy="{y + h*0.18}" r="{w*0.13}" fill="{Y}"/>
  <circle cx="{x + w*0.80}" cy="{y + h*0.18}" r="{w*0.05}" fill="{R}"/>
  <path d="M{x} {y + h*0.70} C {x + w*0.3} {y + h*0.58}, {x + w*0.7} {y + h*0.60}, {x + w} {y + h*0.66} L {x + w} {y + h} L {x} {y + h} Z" fill="#555555"/>
  <path d="M{x} {y + h*0.86} C {x + w*0.35} {y + h*0.80}, {x + w*0.6} {y + h*0.90}, {x + w} {y + h*0.84} L {x + w} {y + h} L {x} {y + h} Z" fill="{B}"/>
  <rect x="{x}" y="{y + h*0.94}" width="{w}" height="{h*0.06}" fill="{P}"/>
  <ellipse cx="{cx}" cy="{cy}" rx="{w*0.24}" ry="{h*0.085}" fill="#8C8C8C"/>
  <ellipse cx="{cx - w*0.02}" cy="{cy - h*0.035}" rx="{w*0.15}" ry="{h*0.035}" fill="{G}"/>
  <circle cx="{cx - w*0.19}" cy="{cy - h*0.035}" r="{w*0.075}" fill="{K}"/>
  <path d="M{cx - w*0.245} {cy - h*0.07} l {w*0.025} {-h*0.05} l {w*0.035} {h*0.035} Z" fill="#8C8C8C"/>
  <path d="M{cx - w*0.165} {cy - h*0.085} l {w*0.035} {-h*0.04} l {w*0.02} {h*0.05} Z" fill="#8C8C8C"/>
  <path d="M{cx + w*0.20} {cy + h*0.02} C {cx + w*0.30} {cy + h*0.05}, {cx + w*0.10} {cy + h*0.11}, {cx - w*0.05} {cy + h*0.08}" stroke="{B}" stroke-width="{w*0.04}" fill="none" stroke-linecap="round"/>
</g>'''


def false_legend(y):
    """偽色の凡例（数値の帯の下に 1 行）。色だけでなく言葉を添える。"""
    b = f'<rect x="16" y="{y-14}" width="408" height="28" rx="14" fill="{PILL}"/>'
    x = 28
    for col, lab in FALSE_COLORS:
        b += f'<rect x="{x}" y="{y-5}" width="10" height="10" rx="2" fill="{col}"/>'
        b += T(x + 14, y + 4, lab, 11, INK, 600, bg=PILL, font=NUM)
        x += 14 + tw(lab, 11) + 12
    return b


def rgb_hist(x, y, w=150, h=80):
    """RGB の明るさの分布。色ごとの山と、右上に色ごとの白とびの印（明かりで R だけ白とび）。"""
    b = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{PILL}"/>'
    base = y + h - 8
    for col, sh, lamp in (("#0A84FF", -0.05, 0.0), ("#30D158", 0.0, 0.15), ("#FF453A", 0.05, 0.55)):
        pts = []
        for i in range(41):
            t = i / 40
            v = (0.8 * math.exp(-((t - 0.28 - sh) / 0.13) ** 2) + 0.3 * math.exp(-((t - 0.6 - sh) / 0.08) ** 2) + 0.05
                 + lamp * math.exp(-((t - 1.0) / 0.04) ** 2))
            pts.append((x + 8 + t * (w - 16), base - min(v, 1) * (h - 30)))
        d = f"M{x+8} {base} " + " ".join(f"L{a:.1f} {c:.1f}" for a, c in pts) + f" L{x+w-8} {base} Z"
        b += f'<path d="{d}" fill="{col}" fill-opacity="0.28" stroke="{col}" stroke-width="1.3"/>'
    for i, (col, lab, clip) in enumerate((("#FF453A", "R", True), ("#30D158", "G", False), ("#0A84FF", "B", False))):
        lx = x + 12 + i * 18
        b += T(lx, y + 18, lab, 11, col, 700, bg=PILL, font=NUM)
        cxr = x + w - 14 - (2 - i) * 14
        b += (f'<rect x="{cxr-5}" y="{y+8}" width="10" height="10" rx="2" fill="{col if clip else "none"}" '
              f'stroke="{col}" stroke-width="1.2"/>')
    return b


def seg_s(y, items, sel, x=16, w=408, bg=SHEET_ROW, size=15):
    """seg と同じ形で、文字の大きさを変えられるもの（長い選択肢のため）。"""
    n = len(items)
    b = f'<rect x="{x}" y="{y}" width="{w}" height="36" rx="18" fill="{bg}"/>'
    cw = w / n
    for i, it in enumerate(items):
        on = it == sel
        if on:
            b += f'<rect x="{x + cw*i + 3:.1f}" y="{y+3}" width="{cw-6:.1f}" height="30" rx="15" fill="#636366"/>'
        b += T(round(x + cw * i + cw / 2, 1), y + 23, it, size, INK, 600 if on else 500, "middle",
               bg="#636366" if on else bg, font=NUM)
    return b


def chip_grid(y, rows, sel, x=16, w=408, gap=8):
    """フレームレートの細かい選択（2 行のカプセル。機種が録れない値は出さない）。"""
    b = ""
    for r, items in enumerate(rows):
        cw = (w - gap * (len(items) - 1)) / len(items)
        for i, it in enumerate(items):
            cx = x + i * (cw + gap)
            on = it == sel
            f = "#636366" if on else SHEET_ROW
            b += f'<rect x="{cx:.1f}" y="{y + r*44}" width="{cw:.1f}" height="36" rx="18" fill="{f}"/>'
            b += T(round(cx + cw / 2, 1), y + r * 44 + 23, it, 15, INK, 600 if on else 500, "middle", bg=f, font=NUM)
    return b


def nav_row(y, label, value, h=52, x=16, w=408, bg=SHEET_ROW, sub=None):
    """シートの中で次へ進む行（値と chevron）。"""
    b = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="14" fill="{bg}"/>'
    b += T(x + 16, y + 33, label, 17, INK, 400, bg=bg)
    b += T(x + w - 40, y + 33, value, 17, DIM, 400, "end", bg=bg, font=NUM)
    b += (f'<path d="M{x+w-26} {y+20} l6 6 l-6 6" fill="none" stroke="{DIM}" stroke-width="2.2" '
          f'stroke-linecap="round" stroke-linejoin="round"/>')
    return b


def sheet_head(top, title, back=False, right=None):
    """カメラの上に出すシートの頭（S-03 と同じ形）。back=True はシートの中で進んだ画面（chevron.left）。"""
    b = f'<rect x="0" y="0" width="{W}" height="{H}" fill="#000" fill-opacity="0.5"/>'
    b += f'<rect x="0" y="{top}" width="{W}" height="{H-top+40}" rx="34" fill="{SHEET}"/>'
    b += f'<rect x="200" y="{top+7}" width="40" height="5" rx="2.5" fill="{FAINT}"/>'
    icon = ic_chev_left(40, top + 44, INK) if back else ic_xmark(44, top + 44, INK)
    b += round_btn(44, top + 44, icon, r=22, fill=SHEET_ROW)
    b += T(220, top + 50, title, 17, INK, 600, "middle", bg=SHEET)
    if right:
        s, _ = chip_auto(424, top + 44, right, fill=SHEET_ROW, size=15, anchor="end")
        b += s
    return b


def keyboard(y0=646, ret="完了"):
    """ソフトウェアキーボード（ダーク。英字。シーンやリールは英数字なので英字の配列）。"""
    KB, KEY, FN = "#2B2B2D", "#5A5A5E", "#3A3A3C"
    b = f'<rect x="0" y="{y0}" width="{W}" height="{H-y0}" fill="{KB}"/>'
    kw, gap = (440 - 8 - 9 * 6) / 10, 6

    def key(x, y, w, s, f=KEY, size=22, fg=INK, wt=400):
        r = f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="44" rx="8" fill="{f}"/>'
        return r + (T(round(x + w / 2, 1), y + 29 if size > 18 else y + 27, s, size, fg, wt, "middle", bg=f, font=NUM) if s else "")
    rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    y = y0 + 8
    for ch in rows[0]:
        pass
    for i, ch in enumerate(rows[0]):
        b += key(4 + i * (kw + gap), y, kw, ch)
    y += 54
    off = 4 + (kw + gap) / 2
    for i, ch in enumerate(rows[1]):
        b += key(off + i * (kw + gap), y, kw, ch)
    y += 54
    b += key(4, y, 50, "", FN)
    b += f'<path d="M29 {y+12} l-9 10 h5 v9 h8 v-9 h5 Z" fill="none" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
    x0 = 4 + 50 + (440 - 8 - 100 - 7 * kw - 6 * gap) / 2
    for i, ch in enumerate(rows[2]):
        b += key(x0 + i * (kw + gap), y, kw, ch)
    b += key(386, y, 50, "", FN)
    b += (f'<path d="M402 {y+22} l7 -8 h17 v16 h-17 Z" fill="none" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
          f'<path d="M414 {y+18} l6 8 M420 {y+18} l-6 8" stroke="{INK}" stroke-width="1.6" stroke-linecap="round"/>')
    y += 54
    b += key(4, y, 92, "123", FN, 16)
    b += key(102, y, 236, "空白", KEY, 16)
    b += key(344, y, 92, ret, "#0A84FF", 16, wt=600)
    # 地球儀と音声入力（キーボードの下）
    gy = y + 76
    b += (f'<circle cx="36" cy="{gy}" r="10" fill="none" stroke="{DIM}" stroke-width="1.6"/>'
          f'<ellipse cx="36" cy="{gy}" rx="4.5" ry="10" fill="none" stroke="{DIM}" stroke-width="1.4"/>'
          f'<path d="M26 {gy} h20" stroke="{DIM}" stroke-width="1.4"/>')
    b += (f'<rect x="399" y="{gy-11}" width="8" height="14" rx="4" fill="{DIM}"/>'
          f'<path d="M397 {gy-1} a6 6 0 0 0 12 0 M403 {gy+5} v5" fill="none" stroke="{DIM}" stroke-width="1.6"/>')
    return b


# ---- 帯（操作の帯と同じカード）----
def band_card(y0, h, x0=12, x1=428):
    return f'<rect x="{x0}" y="{y0}" width="{x1-x0}" height="{h}" rx="24" fill="{PILL}"/>'


def band_ev3(zy):
    """明るさの補正を ±3 に（F33）。目盛りは露出計と同じ ±3。"""
    H_ = 146
    y0 = zy - 38 - H_
    b = band_card(y0, H_) + band_head(12, 428, y0, "明るさの補正", "+1.3", chips=(("0 に戻す", 80),))
    b += ruler(70, 370, y0 + 66, EV3_STOPS, "+1.3", {"−3", "−2", "−1", "0", "+1", "+2", "+3"}, step=14, uid="ev3")
    b += pm_btn(42, y0 + 84, False) + pm_btn(398, y0 + 84, True)
    b += T(32, y0 + H_ - 18, "−3〜＋3 まで、1/3 段ずつ動かせます", 13, DIM, 500, bg=PILL)
    return b


def band_aperture(zy):
    """可変絞り（F36。対応機種だけ）。"""
    H_ = 146
    y0 = zy - 38 - H_
    b = band_card(y0, H_) + band_head(12, 428, y0, "絞り", "F2.8")
    b += ruler(70, 370, y0 + 66, F_STOPS, "F2.8", {"F1.4", "F2", "F2.8", "F4"}, step=22, uid="fno")
    b += pm_btn(42, y0 + 84, False) + pm_btn(398, y0 + 84, True)
    b += T(32, y0 + H_ - 18, "絞ると背景のぼけが減り、暗くなります", 13, DIM, 500, bg=PILL)
    return b


def band_rack(zy):
    """ピント送り（F34 ラックフォーカス）。ピントの帯の下に、覚えた 3 つの位置と移す時間。"""
    H_ = 268
    y0 = zy - 38 - H_
    b = band_card(y0, H_) + band_head(12, 428, y0, "ピント", "手動")
    b += ruler(70, 370, y0 + 66, FOCUS_STOPS, "0.55", {"0.00", "0.25", "0.50", "0.75", "1.00"}, step=12,
               label=lambda s: "", uid="rack")
    # 覚えた位置の印（目盛りの上の小さな三角と番号）
    for n, v in (("1", 0.20), ("3", 0.85)):
        x = 220 + (v - 0.55) * 20 * 12
        if 70 < x < 370:
            b += f'<path d="M{x-5:.1f} {y0+56} h10 l-5 7 Z" fill="{INK}" fill-opacity="0.8"/>'
            b += T(round(x, 1), y0 + 52, n, 11, INK, 700, "middle", bg=PILL, font=NUM)
    b += pm_btn(42, y0 + 84, False) + pm_btn(398, y0 + 84, True)
    b += T(42, y0 + 118, "近く", 11, DIM, 500, "middle", bg=PILL) + T(398, y0 + 118, "遠く", 11, DIM, 500, "middle", bg=PILL)
    b += f'<line x1="32" y1="{y0+132}" x2="408" y2="{y0+132}" stroke="{FAINT}" stroke-width="0.8"/>'
    b += T(32, y0 + 156, "ピント送り", 13, DIM, 600, bg=PILL)
    # 3 つの位置のボタン（押すとその位置へ移す。いま居る位置は白地に黒。長押しで覚え直す）
    for i, (n, sub, on) in enumerate((("1", "0.20", False), ("2", "0.55", True), ("3", "0.85", False))):
        x = 28 + i * 72
        f = INK if on else SURF
        b += f'<rect x="{x}" y="{y0+168}" width="64" height="44" rx="14" fill="{f}"/>'
        b += T(x + 32, y0 + 187, n, 15, "#000" if on else INK, 700, "middle", bg=f, font=NUM)
        b += T(x + 32, y0 + 204, sub, 11, "#3A3A3C" if on else DIM, 600, "middle", bg=f, font=NUM)
    b += T(244, y0 + 182, "移す時間", 11, DIM, 600, bg=PILL)
    for i, (s, on) in enumerate((("0.5", False), ("1", False), ("2 秒", True), ("4", False))):
        x = 244 + i * 42
        f = INK if on else SURF
        b += f'<rect x="{x}" y="{y0+190}" width="38" height="28" rx="14" fill="{f}"/>'
        b += T(x + 19, y0 + 209, s, 11 if len(s) > 2 else 13, "#000" if on else INK, 600, "middle", bg=f, font=NUM)
    b += T(32, y0 + 236, "押すとその位置へ 2 秒でなめらかに移します。", 13, DIM, 500, bg=PILL)
    b += T(32, y0 + 256, "長押しで、いまのピントを覚え直します。", 13, DIM, 500, bg=PILL)
    return b


def band_audio(zy):
    """音声の帯（F35）。情報の行の音声のレベルを押すと開く。VU のメーターと外部マイクの入力の大きさ。"""
    H_ = 258
    y0 = zy - 38 - H_
    b = band_card(y0, H_) + band_head(12, 428, y0, "音声", chips=(("音の設定", 84),))
    b += T(32, y0 + 58, "VU（0 VU ＝ −18 dBFS）", 11, DIM, 600, bg=PILL, font=NUM)
    sx0, sx1 = 52, 404
    marks = [("−20", 0.0), ("−10", 0.33), ("−7", 0.45), ("−5", 0.55), ("−3", 0.66), ("0", 0.82), ("+3", 1.0)]
    for k, (ch, lv) in enumerate((("L", 0.70), ("R", 0.64))):
        yy = y0 + 72 + k * 18
        b += T(32, yy + 10, ch, 11, DIM, 700, bg=PILL, font=NUM)
        b += f'<rect x="{sx0}" y="{yy}" width="{sx1-sx0}" height="10" rx="3" fill="{FAINT}"/>'
        b += f'<rect x="{sx0}" y="{yy}" width="{(sx1-sx0)*lv:.1f}" height="10" rx="3" fill="{INK}"/>'
    zx = sx0 + (sx1 - sx0) * 0.82
    b += f'<rect x="{zx:.1f}" y="{y0+70}" width="{sx1-zx:.1f}" height="30" fill="none" stroke="{INK}" stroke-opacity="0.5" stroke-dasharray="2 2"/>'
    for s, f in marks:
        x = sx0 + (sx1 - sx0) * f
        b += T(round(x, 1), y0 + 124, s, 11, DIM, 500, "middle", bg=PILL, font=NUM)
    b += f'<line x1="32" y1="{y0+138}" x2="408" y2="{y0+138}" stroke="{FAINT}" stroke-width="0.8"/>'
    b += T(32, y0 + 162, "入力の大きさ（USB-C マイク）", 13, DIM, 600, bg=PILL)
    b += T(408, y0 + 162, "+6 dB", 15, INK, 700, "end", bg=PILL, font=NUM)
    b += pm_btn(42, y0 + 192, False, r=16) + pm_btn(398, y0 + 192, True, r=16)
    b += ruler(70, 370, y0 + 180, GAIN_STOPS, "+6", {"−12", "−6", "0", "+6", "+12"}, step=11, uid="gain")
    s, _ = tag(28, y0 + 236, "イヤホンで聞いています", icon=ic_phones, fill=SURF, size=13)
    return b + s


def band_interval(zy):
    """タイムラプスの間隔と長さ（F33）。記録形式の横の「2 秒ごと」を押すと開く。"""
    H_ = 222
    y0 = zy - 38 - H_
    b = band_card(y0, H_) + band_head(12, 428, y0, "間隔", "2 秒ごと", chips=())
    b += ruler(70, 370, y0 + 66, TL_STOPS, "2 秒", {"2 秒", "10 秒", "1 分", "10 分"}, step=34, uid="tl")
    b += pm_btn(42, y0 + 84, False) + pm_btn(398, y0 + 84, True)
    b += T(32, y0 + 132, "長さ", 13, DIM, 600, bg=PILL)
    x = 72
    for s, on in (("止めるまで", False), ("10 分", False), ("30 分", True), ("1 時間", False), ("2 時間", False)):
        w = tw(s, 13) + 18
        f = INK if on else SURF
        b += f'<rect x="{x:.1f}" y="{y0+114}" width="{w:.1f}" height="28" rx="14" fill="{f}"/>'
        b += T(round(x + w / 2, 1), y0 + 133, s, 13, "#000" if on else INK, 600, "middle", bg=f, font=NUM)
        x += w + 6
    b += T(32, y0 + 172, "30 分撮ると、30fps で 30 秒のビデオになります。", 13, INK, 600, bg=PILL)
    b += T(32, y0 + 196, "間隔は 2 秒〜10 分。録画中も無音です。", 13, DIM, 500, bg=PILL)
    return b


def view_band_video(zy, x0=12, x1=428):
    """表示の帯（ビデオ）：確認の表示に偽色、枠の並びにセーフエリア（% は帯の中で替える）。"""
    H_ = 300
    y0 = zy - 38 - H_
    b = band_card(y0, H_)
    b += T(32, y0 + 28, "確認の表示", 13, DIM, 600, bg=PILL)
    x = 28
    for lab, on in (("ピントの縁取り", False), ("白とびの縞", False), ("偽色", False), ("波形", True)):
        s, w = chip_auto(x, y0 + 56, lab, on=on, fill=SURF)
        b += s
        x += w + 8
    # 構図の線（三分割を選んでいる。色は緑・濃さ 60% の見本）
    ry = y0 + 102
    b += T(32, ry, "構図の線", 13, DIM, 600, bg=PILL)
    b += T(408, ry, "緑・60%", 13, DIM, 500, "end", bg=PILL, font=NUM)
    b += f'<defs><clipPath id="vbv1"><rect x="12" y="{ry+6}" width="416" height="80"/></clipPath></defs><g clip-path="url(#vbv1)">'
    for i, (k, n) in enumerate([("none", "なし")] + [(k, n) for k, n, _ in GUIDE_LINES][:6]):
        cx = 52 + i * 70
        b += guide_icon(k, cx - 20, ry + 12, 40, INK, SURF)
        if k == "thirds":
            b += f'<rect x="{cx-24}" y="{ry+8}" width="48" height="48" rx="12" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        if cx + 30 <= 428:
            b += T(cx, ry + 74, n, 11, INK if k == "thirds" else DIM, 700 if k == "thirds" else 500, "middle", bg=PILL)
    b += '</g>'
    # 枠：セーフエリアを選び、右に % の増減
    ry = y0 + 202
    b += T(32, ry, "枠", 13, DIM, 600, bg=PILL)
    b += pm_btn(316, ry - 5, False, r=14) + T(362, ry, "90%", 15, INK, 700, "middle", bg=PILL, font=NUM) + pm_btn(408, ry - 5, True, r=14)
    b += f'<defs><clipPath id="vbv2"><rect x="12" y="{ry+12}" width="416" height="80"/></clipPath></defs><g clip-path="url(#vbv2)">'
    items = [("none", "なし"), ("safe", "セーフ 90%"), ("1:1", "1:1"), ("4:5", "4:5"), ("9:16", "9:16"), ("16:9", "16:9")]
    for i, (k, n) in enumerate(items):
        cx = 52 + i * 70
        if k == "safe":
            b += f'<rect x="{cx-20}" y="{ry+12}" width="40" height="40" rx="8.8" fill="{SURF}"/>'
            b += f'<rect x="{cx-15}" y="{ry+12}" width="30" height="40" fill="none" stroke="{INK}" stroke-opacity="0.45" stroke-width="1"/>'
            b += f'<rect x="{cx-12}" y="{ry+16}" width="24" height="32" fill="none" stroke="{INK}" stroke-width="1.4"/>'
        else:
            b += guide_icon(k, cx - 20, ry + 12, 40, INK, SURF, frame=True)
        on = k == "safe"
        if on:
            b += f'<rect x="{cx-24}" y="{ry+8}" width="48" height="48" rx="12" fill="none" stroke="{INK}" stroke-width="2.5"/>'
        if cx + 30 <= 428:
            b += T(cx, ry + 74, n, 11, INK if on else DIM, 700 if on else 500, "middle", bg=PILL, font=NUM)
    b += '</g>'
    return b


# ---- カメラ画面（写真のプロ）----
def camera_pro_x_photo(state):
    """state: ev3（明るさの補正 ±3）/ rgb（RGB の明るさの分布）/ aperture（可変絞り。対応機種だけ）"""
    G = GL
    W_, PY_, PH_, zy = G["W"], G["PY"], G["PH"], G["zy"]
    uid = f"px{state}"
    b = scene(0, PY_, W_, PH_, uid) + guide_lines("thirds", 0, PY_, W_, PH_) + ic_level(W_ / 2, PY_ + PH_ / 2)
    b += top_row_g(G, "HEIF 48MP")
    cells = cells_a("on")
    if state == "ev3":
        cells = [c if c[0] != "EV" else ("EV", "+1.3", True, True) for c in cells]
    if state == "aperture":   # 絞りを持つ機種だけ、数値の帯に「絞り」が増える（6 つ。値 1 つは 48pt 以上）
        cells = cells[:2] + [("絞り", "F2.8", True, True)] + cells[2:]
    b += pro_band_g(G, PY_, cells)
    band = state in ("ev3", "aperture")
    if state == "rgb":
        b += rgb_hist(16, PY_ + 64)
    if state == "ev3":
        b += band_ev3(zy)
    elif state == "aperture":
        b += band_aperture(zy)
    else:
        b += lens_pill(W_ / 2, zy, "1")
        b += assign_buttons(xr=W_ - 16, ybot=zy - 52)
    b += lut_chip(zy) + look_chip(zy, xr=W_ - 16)
    b += info_row(G, "残り 2,418 枚", "水平 0.3°")
    b += mode_row(G["mode"], "写真", cx=W_ / 2, width=W_)
    sh = G["sh"]
    b += thumb(40, sh - 24, uid=uid) + shutter(W_ / 2, sh) + round_btn(W_ - 64, sh, ic_flip(W_ - 64, sh), r=24)
    return b


# ---- カメラ画面（ビデオのプロ）----
VMODES = ["書類", "ポートレート", "写真", "ビデオ", "スロー", "タイムラプス", "空間ビデオ"]


def bottom_video(rec=False, uid="pvx", mode="ビデオ", still=True):
    """モードの列とシャッターの列（ビデオ）。録画中：左は録画中の静止画、中央は停止、右は「画面を暗くする」。"""
    if not rec:
        return (mode_row(768, mode, bg=PILL, modes=VMODES) + thumb(40, 812, uid=uid) + shutter(220, 836, "video")
                + round_btn(376, 836, ic_flip(376, 836), r=24))
    b = ""
    if still:
        b += f'<circle cx="64" cy="836" r="26" fill="{SURF}"/><circle cx="64" cy="836" r="16" fill="none" stroke="{INK}" stroke-width="2.5"/>'
    return b + shutter(220, 836, "stop") + round_btn(376, 836, ic_moon(376, 836), r=26)


def rec_top(time="00:03:12"):
    return (ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600) + f'<rect x="160" y="62" width="120" height="34" rx="17" fill="{REC}"/>'
            + T(220, 85, time, 17, INK, 600, "middle", bg=REC, font=NUM) + round_btn(404, 79, ic_torch(404, 79)))


def camera_pro_x_video(state):
    """S-02 のプロに F33〜F36 を足した形。state:
    base（割り当てたボタン 3 つ・撮る向きの固定の印）/ dim（録画中に画面を暗くした）/ false（偽色と凡例）/ safe（セーフエリア・線の色）
    / rack（ピント送り）/ audio（音声の帯）/ tc（タイムコード・スレート）/ tc-rec（録画中。タイムコードは赤）
    / anam（伸ばして表示）/ opengate（全面 4:3）/ hdmi（外のモニター）"""
    zy = 670
    uid = f"pvx{state}"
    rec = state in ("dim", "tc-rec")
    if state == "dim":
        # 画面を暗くした：プレビューをごく暗くし、操作はすべて隠す。録画の印と経過時間だけ残す。触れると戻る
        b = f'<g opacity="0.12">{scene(0, VY, 440, 782, uid)}</g>'
        b += f'<rect x="160" y="62" width="120" height="34" rx="17" fill="{REC}"/>'
        b += T(220, 85, "00:14:06", 17, INK, 600, "middle", bg=REC, font=NUM)
        b += T(220, 478, "画面を暗くしています", 15, DIM, 600, "middle")
        b += T(220, 502, "触れると元に戻ります。録画は続いています", 13, DIM, 500, "middle")
        return b
    if state == "false":
        b = false_scene(0, VY, 440, 782, uid)
    elif state == "anam":
        # 横に持って撮っている。画は回して表示（文字と操作は回さない）。1.33 倍に伸ばすと 2.37:1
        ph = 782 / 2.37
        x0 = 220 - ph / 2
        b = f'<rect x="0" y="{VY}" width="440" height="782" fill="#000"/>'
        b += f'<g transform="translate({x0:.1f} {VY+782}) rotate(-90)">{scene(0, 0, 782, ph, uid)}</g>'
        b += f'<rect x="{x0:.1f}" y="{VY}" width="{ph:.1f}" height="782" fill="none" stroke="{INK}" stroke-opacity="0.6"/>'
    elif state == "opengate":
        b = scene(0, PY, 440, PH, uid)
    else:
        b = scene(0, VY, 440, 782, uid)
    if state == "safe":
        b += guide_lines("thirds", 0, VY, 440, 782, c=GRID_GREEN, op=0.6, sw=1.2)
        sx, sy = 440 * 0.05, VY + 782 * 0.05
        b += f'<rect x="{sx}" y="{sy:.1f}" width="{440*0.9}" height="{782*0.9:.1f}" fill="none" stroke="{GRID_GREEN}" stroke-opacity="0.6" stroke-width="1.2" stroke-dasharray="6 4"/>'
    elif state == "opengate":
        # 全面（4:3）で録って、あとで 9:16 と 16:9 に切り出す目安
        fw = PH * 9 / 16
        b += f'<rect x="{220-fw/2:.1f}" y="{PY}" width="{fw:.1f}" height="{PH}" fill="none" stroke="{INK}" stroke-opacity="0.75" stroke-dasharray="6 4"/>'
        fh = 440 * 9 / 16
        b += f'<rect x="0" y="{PY+PH/2-fh/2:.1f}" width="440" height="{fh:.1f}" fill="none" stroke="{INK}" stroke-opacity="0.75" stroke-dasharray="6 4"/>'
        b += chip_auto(220 + fw / 2 - 8, PY + 94, "9:16", anchor="end", size=11, pad=16)[0]
        b += chip_auto(8, PY + PH / 2 - fh / 2 + 22, "16:9", size=11, pad=16)[0]
    elif state not in ("anam", "false"):
        b += guide_lines("thirds", 0, VY, 440, 782)
    if state not in ("anam",):
        b += ic_level(220, 405 if state == "opengate" else 497)
    # 上の行
    fmt = {"anam": "4K 24 HDR", "opengate": "全面 4:3 24", "tc": "ProRes 4K 24", "tc-rec": "ProRes 4K 24",
           "audio": "4K 24 HDR"}.get(state, "4K 24 HDR")
    if rec:
        b += rec_top("00:00:41")
    else:
        b += top_row(fmt, right=("pip", "torch", "gear"))
    pyb = PY if state == "opengate" else VY
    # 数値の帯
    over = {}
    if state == "rack":
        over["ピント"] = ("0.55", True, True)
    if state == "audio":
        pass
    b += pro_band_g(GL, pyb, cells_v(**over), toggle=not rec, view_open=state == "safe")
    # 数値の帯の下の印
    ty = pyb + 80
    if state == "base":
        b += tag(16, ty, "向き：横で固定", icon=ic_lockrot)[0]
    elif state == "false":
        b += false_legend(ty)
    elif state == "anam":
        b += tag(16, ty, "伸ばして表示 1.33×（記録は伸ばしません）")[0]
    elif state == "hdmi":
        b += tag(16, ty, "外のモニターに出しています　1920×1080", icon=ic_display)[0]
    elif state in ("tc", "tc-rec"):
        b += tag(16, ty, "シーン 12・テイク 3", icon=ic_slate)[0]
        tc = "TC 01:02:51:08" if rec else "TC 01:02:10:00"
        b += tag(424, ty, tc, fill=REC if rec else PILL, anchor="end")[0]
    # 帯・下のボタン
    band = state in ("safe", "rack", "audio")
    zy_ = 660 if state == "opengate" else zy
    if state == "safe":
        b += view_band_video(zy_)
    elif state == "rack":
        b += band_rack(zy_)
    elif state == "audio":
        b += band_audio(zy_)
    if not rec:
        if not band:
            b += lens_pill(220, zy_, "1")
        b += lut_chip(zy_) + look_chip(zy_, xr=424)
    if not band:
        on = {"base": ("向き固定",), "false": ("偽色",)}.get(state, ())
        b += assign_buttons(on=on, ybot=zy_ - 52)
    # 情報の行
    if state == "opengate":
        b += info_row(GL, "残り 1 時間 10 分", "水平 0.3°")
        b += mode_row(760, "ビデオ", modes=VMODES)
        b += thumb(40, 812, uid=uid) + shutter(220, 836, "video") + round_btn(376, 836, ic_flip(376, 836), r=24)
        return b
    meter = "ppm" if state in ("tc", "tc-rec") else "vu"
    left = {"tc": "残り 38 分", "tc-rec": "残り 37 分"}.get(state, "残り 1 時間 52 分")
    b += info_capsule(710, left, meter, lv=(0.74, 0.66) if state == "audio" else (0.62, 0.55))
    if state == "audio":   # 帯を開いている音声のレベルに白い輪
        b += f'<rect x="{28 + tw(left, 13) + 8:.1f}" y="707" width="{340 - 28 - tw(left, 13) - 2:.1f}" height="34" rx="17" fill="none" stroke="{INK}" stroke-width="1.5"/>'
    b += bottom_video(rec, uid)
    return b


def camera_timelapse(state):
    """タイムラプス（F33。モードの列に足す）。state: tl（待機。間隔の帯を開いた）/ tl-rec（撮影中）"""
    uid = f"tl{state}"
    b = scene(0, VY, 440, 782, uid) + guide_lines("thirds", 0, VY, 440, 782) + ic_level(220, 497)
    zy = 670
    if state == "tl-rec":
        b += rec_top("00:12:40")
        # 経過の印：左に次の 1 コマまでの輪（2 秒ごと）、続けてコマ数・できあがりの長さ・あと何分
        cw_ = 300
        cx0, cy0 = 220 - cw_ / 2, VY + 30
        b += f'<rect x="{cx0}" y="{cy0-17}" width="{cw_}" height="34" rx="17" fill="{PILL}"/>'
        b += f'<circle cx="{cx0+22}" cy="{cy0}" r="8" fill="none" stroke="{FAINT}" stroke-width="2.5"/>'
        b += f'<path d="M{cx0+22} {cy0-8} A8 8 0 0 1 {cx0+30} {cy0}" fill="none" stroke="{INK}" stroke-width="2.5" stroke-linecap="round"/>'
        b += T(cx0 + 40, cy0 + 5, "380 コマ・ビデオ 0:12・あと 17:20", 13, INK, 600, bg=PILL, font=NUM)
        b += bottom_video(True, uid, still=False)
        return b
    # 上の行：記録形式の右に間隔のカプセル（押すと間隔の帯。開いているあいだ白地に黒）
    b += ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600)
    fw = tw("4K 30", 15) + 24
    b += chip(96 + fw / 2, 79, "4K 30", w=fw)
    iw = tw("2 秒ごと", 15) + 24
    b += chip(96 + fw + 8 + iw / 2, 79, "2 秒ごと", fill=INK, w=iw, fg="#000")
    b += round_btn(352, 79, ic_torch(352, 79)) + round_btn(404, 79, ic_gear(404, 79))
    b += pro_toggle(16, VY + 30, False, w=54)
    b += band_interval(zy)
    b += look_chip(zy, xr=424)
    b += mode_row(768, "タイムラプス", bg=PILL, modes=VMODES)
    b += thumb(40, 812, uid=uid) + shutter(220, 836, "video") + round_btn(376, 836, ic_flip(376, 836), r=24)
    return b


# ---- 記録形式のシート（S-03）に足すもの ----
def format_sheet_pro(part):
    """S-03 ビデオ（プロ）。シートを最大まで広げた形。part: top（解像度〜伸ばし）/ more（下へ送った：H.264 のビットレート〜）"""
    b = camera_video()
    top = 60
    b += sheet_head(top, "ビデオの記録形式", right="プリセット")
    y = top + 92

    def label(y, s):
        return T(32, y, s, 13, DIM, 600, bg=SHEET)

    def note(y, lines):
        return "".join(T(32, y + k * 20, ln, 13, DIM, 400, bg=SHEET) for k, ln in enumerate(lines))
    if part == "top":
        b += label(y, "解像度") + seg_s(y + 12, ["4K", "1080p", "全面 4:3"], "4K")
        y += 84
        b += label(y, "フレームレート") + chip_grid(y + 12, [["23.98", "24", "25", "29.97", "30"],
                                                          ["48", "50", "59.94", "60", "100", "120"]], "24")
        b += note(y + 120, ["この機種で録れるものだけを出します。"])
        y += 160
        b += label(y, "形式") + seg_s(y + 12, ["HEVC", "H.264", "ProRes"], "ProRes")
        y += 84
        b += label(y, "ProRes の種類") + seg_s(y + 12, ["422 HQ", "422", "422 LT", "Proxy"], "422 LT")
        y += 84
        b += label(y, "色") + seg_s(y + 12, ["SDR", "HDR", "Log"], "Log")
        y += 84
        b += label(y, "レンズの伸ばし（アナモルフィック）") + seg_s(y + 12, ["なし", "1.33×", "1.55×", "2.0×"], "なし")
        b += note(y + 68, ["伸ばすのは表示だけで、記録は伸ばしません。"])
        b += T(32, y + 112, "残り 1 時間 4 分（ProRes 422 LT・4K 24）", 15, INK, 600, bg=SHEET, font=NUM)
        return b
    b += label(y, "形式") + seg_s(y + 12, ["HEVC", "H.264", "ProRes"], "H.264")
    y += 84
    b += label(y, "ビットレート") + seg_s(y + 12, ["最大", "高", "中", "低"], "高")
    b += note(y + 68, ["高：1 分 約 0.6 GB（4K 24 の目安）"])
    y += 104
    b += label(y, "手ぶれ補正") + seg_s(y + 12, ["オフ", "標準", "シネマティック", "最強"], "標準", size=13)
    b += note(y + 68, ["最強では、写る範囲が少し狭くなります。"])
    y += 104
    b += label(y, "ちらつき防止") + seg_s(y + 12, ["オフ", "50Hz", "60Hz"], "50Hz")
    b += note(y + 68, ["蛍光灯や LED のちらつきに合うシャッター速度だけにします。",
                       "東日本は 50Hz、西日本は 60Hz が目安です。"])
    y += 124
    b += nav_row(y, "マイク", "USB-C マイク")
    b += nav_row(y + 60, "音", "PCM 48kHz ステレオ")
    b += T(32, y + 150, "残り 2 時間 41 分（H.264 高・4K 24）", 15, INK, 600, bg=SHEET, font=NUM)
    return b


def audio_sheet():
    """S-03-audio 音（記録形式のシートの中で進む画面。F35）。"""
    b = camera_video()
    top = 150
    b += sheet_head(top, "音", back=True)
    y = top + 92
    for lab, items, sel, sz in (("形式", ["AAC", "リニア PCM"], "リニア PCM", 15),
                                ("チャンネル", ["モノ", "ステレオ", "デュアルモノ", "4ch"], "ステレオ", 13),
                                ("サンプルレート", ["44.1kHz", "48kHz"], "48kHz", 15),
                                ("メーター", ["VU", "PPM"], "VU", 15),
                                ("基準", ["−18 dBFS", "−20 dBFS"], "−18 dBFS", 15)):
        b += T(32, y, lab, 13, DIM, 600, bg=SHEET) + seg_s(y + 12, items, sel, size=sz)
        y += 80
    b += f'<rect x="16" y="{y}" width="408" height="62" rx="14" fill="{SHEET_ROW}"/>'
    b += T(32, y + 27, "イヤホンで聞く", 17, INK, 400, bg=SHEET_ROW)
    b += T(32, y + 48, "スピーカーからは鳴らしません", 13, DIM, 400, bg=SHEET_ROW)
    b += toggle(345, y + 17, True, PAL["dark"])
    y += 90
    for k, ln in enumerate(["4ch は 4ch のマイクをつないだときだけ出します。",
                            "イヤホンをつないでいないあいだは聞けません。"]):
        b += T(32, y + k * 20, ln, 13, DIM, 400, bg=SHEET)
    return b


SLATE = [("作品名", "雨やどりの午後"), ("カメラ", "A"), ("リール", "A002"), ("シーン", "12"), ("テイク", "3"),
         ("メモ", "窓ぎわ・ゆっくり寄る")]


def slate_rows(y, focus=None):
    b = f'<rect x="16" y="{y}" width="408" height="{len(SLATE)*52}" rx="14" fill="{SHEET_ROW}"/>'
    for i, (lab, val) in enumerate(SLATE):
        ry = y + i * 52
        if i:
            b += f'<line x1="32" y1="{ry}" x2="424" y2="{ry}" stroke="{FAINT}" stroke-width="0.8"/>'
        b += T(32, ry + 33, lab, 17, DIM, 400, bg=SHEET_ROW)
        if lab == "テイク":   # 数字は − ＋ で（キーボードを出さない）
            b += T(300, ry + 33, val, 17, INK, 600, "middle", bg=SHEET_ROW, font=NUM)
            b += pm_btn(256, ry + 26, False, r=15, fill="#3A3A3C") + pm_btn(392, ry + 26, True, r=15, fill="#3A3A3C")
            continue
        v = "12A" if (focus == lab) else val
        b += T(120, ry + 33, v, 17, INK, 400, bg=SHEET_ROW, font=NUM)
        if focus == lab:   # 入力中：文字の後ろに入力位置の線
            x = 120 + tw(v, 17) + 2
            b += f'<rect x="{x:.1f}" y="{ry+15}" width="2" height="24" rx="1" fill="#0A84FF"/>'
            b += round_btn(396, ry + 26, ic_xmark(396, ry + 26, SHEET_ROW, s=4), r=9, fill=DIM)
    return b


def slate_sheet(kb=False):
    """S-03-slate スレート（F35）。録画の前に、次のテイクの情報を入れる。直前のテイクに良いテイクの印。"""
    b = camera_pro_x_video("tc")
    if kb:   # シーンを入力中：シートは最大まで広がり、入れている行がキーボードの上に見える位置まで送る
        top = 60
        b += sheet_head(top, "スレート")
        b += T(32, top + 92, "次のテイク", 13, DIM, 600, bg=SHEET)
        b += slate_rows(top + 104, focus="シーン")
        b += T(32, top + 440, "英字と数字で入れます（ファイル名に使うため）。", 13, DIM, 400, bg=SHEET)
        b += keyboard(646)
        return b
    top = 110
    b += sheet_head(top, "スレート")
    y = top + 92
    b += T(32, y, "直前のテイク", 13, DIM, 600, bg=SHEET)
    b += f'<rect x="16" y="{y+12}" width="408" height="62" rx="14" fill="{SHEET_ROW}"/>'
    b += T(32, y + 39, "シーン 12・テイク 2", 17, INK, 400, bg=SHEET_ROW)
    b += T(32, y + 60, "0:42・A002_S12_T02", 13, DIM, 400, bg=SHEET_ROW, font=NUM)
    w = tw("良いテイク", 13) + 44
    b += f'<rect x="{408-w:.1f}" y="{y+26}" width="{w:.1f}" height="34" rx="17" fill="{INK}"/>'
    b += ic_star(408 - w + 20, y + 43, "#000", r=7) + T(round(408 - w + 34, 1), y + 48, "良いテイク", 13, "#000", 600, bg=INK)
    y += 108
    b += T(32, y, "次のテイク", 13, DIM, 600, bg=SHEET)
    b += slate_rows(y + 12)
    y += 12 + len(SLATE) * 52 + 28
    for k, ln in enumerate(["録画を止めると、テイクを 1 つ進めます。",
                            "ファイル名と、ビデオの情報（メタデータ）に入れます。"]):
        b += T(32, y + k * 20, ln, 13, DIM, 400, bg=SHEET)
    return b


PRESETS = [("夜の室内 24p", "4K 24 HEVC・WB 3200K・50Hz", True), ("舞台 Log", "ProRes 422 LT・Log・LUT は表示だけ", False),
           ("夕方のタイムラプス", "5 秒ごと・4K 30・WB 5600K", False), ("会議の記録", "1080p 30 H.264・AAC モノ", False)]


def preset_sheet(save=False):
    """S-03-preset プリセット（F36）。記録形式のシートの「プリセット」から進む。save=True は保存の名前を入れるところ。"""
    b = camera_video()
    top = 150
    b += sheet_head(top, "プリセット", back=True)
    b += T(408, top + 50, "編集", 17, "#409CFF", 400, "end", bg=SHEET)
    y = top + 84
    b += option_rows(y, PRESETS)
    y += len(PRESETS) * 62 + 16
    b += f'<rect x="16" y="{y}" width="408" height="52" rx="14" fill="{SHEET_ROW}"/>'
    b += T(32, y + 33, "いまの設定を保存…", 17, "#409CFF", 400, bg=SHEET_ROW)
    y += 80
    for k, ln in enumerate(["記録形式・明るさ・ピント・WB・LUT・音・構図の線と枠を", "まとめて覚えます。選ぶと全部をその値にします。",
                            "手動の値も、プリセットから選んだときは戻します。"]):
        b += T(32, y + k * 20, ln, 13, DIM, 400, bg=SHEET)
    if not save:
        return b
    # 名前を入れるアラート（キーボードの上に収める）
    b += f'<rect x="0" y="0" width="{W}" height="{H}" fill="#000" fill-opacity="0.4"/>'
    ax, aw, ay, ah = 70, 300, 330, 252
    AL = "#2C2C2E"
    b += f'<rect x="{ax}" y="{ay}" width="{aw}" height="{ah}" rx="28" fill="{AL}"/>'
    b += T(220, ay + 40, "プリセットを保存", 17, INK, 700, "middle", bg=AL)
    for k, ln in enumerate(["いまの記録形式・明るさ・ピント・WB・", "LUT・音・構図の線と枠を覚えます。"]):
        b += T(220, ay + 66 + k * 19, ln, 13, INK, 400, "middle", bg=AL)
    b += f'<rect x="{ax+20}" y="{ay+112}" width="{aw-40}" height="40" rx="10" fill="{SHEET}"/>'
    b += T(ax + 32, ay + 138, "雨の窓ぎわ", 17, INK, 400, bg=SHEET)
    b += f'<rect x="{ax+32+tw("雨の窓ぎわ", 17)+2:.1f}" y="{ay+120}" width="2" height="24" rx="1" fill="#0A84FF"/>'
    b += f'<rect x="{ax+20}" y="{ay+176}" width="124" height="48" rx="24" fill="#3A3A3C"/>'
    b += T(ax + 82, ay + 206, "キャンセル", 17, INK, 500, "middle", bg="#3A3A3C")
    b += f'<rect x="{ax+156}" y="{ay+176}" width="124" height="48" rx="24" fill="#0A84FF"/>'
    b += T(ax + 218, ay + 206, "保存", 17, INK, 700, "middle", bg="#0A84FF")
    b += keyboard(646)
    return b


# ---- 設定（S-07）に足す行（F33〜F36）----
def settings_pro_x(mode, part="a", ax5=False):
    """part: a（ビデオの記録・構図の線・確認の表示）/ b（割り当てるボタン・外のモニター・Apple Watch）"""
    p = sheet_pal(mode)
    b = status_bar(p)
    b += glass_btn(40, 84, ic_xmark(40, 84, p["LABEL"]), p)
    b += T(220, 90, "設定", 17, p["LABEL"], 600, "middle", bg=p["BG"])
    arrows = lambda x, yy, s=1.0: (f'<path d="M{x} {yy-4*s} l{5*s} {-5*s} l{5*s} {5*s} M{x} {yy+4*s} l{5*s} {5*s} l{5*s} {-5*s}" fill="none" '
                                   f'stroke="{p["SUB"]}" stroke-width="{1.8*s}" stroke-linecap="round" stroke-linejoin="round"/>')
    if ax5:
        y = 128
        b += T(24, y + 18, "ビデオの記録", 13, p["SUB"], 600, bg=p["BG"])
        b += f'<rect x="16" y="{y+30}" width="408" height="{956-y-30}" rx="14" fill="{p["CELL"]}"/>'
        yy = y + 100
        for k, (lines, val) in enumerate(((["ファイル名の", "付け方"], ["リール・", "シーン・", "テイク"]),
                                          (["保存先"], ["写真アプリ"]), (["プロキシを", "作る"], None))):
            if k:
                b += f'<line x1="32" y1="{yy-52}" x2="424" y2="{yy-52}" stroke="{p["SEP"]}"/>'
            for j, ln in enumerate(lines):
                b += T(32, yy + j * 64, ln, 53, p["LABEL"], 400, bg=p["CELL"])
            vy = yy + len(lines) * 64
            if val is None:   # トグルは文字の下
                b += (f'<rect x="32" y="{vy-44}" width="94" height="42" rx="21" fill="{p["ON"]}"/>'
                      f'<circle cx="105" cy="{vy-23}" r="18" fill="#FFFFFF"/>')
                yy = vy + 64
            else:
                for j, ln in enumerate(val):
                    b += T(32, vy + j * 64, ln, 53, p["SUB"], 400, bg=p["CELL"])
                last = val[-1]
                b += (arrows(32 + sum(36 if ch.isascii() else 53 for ch in last) + 20, vy + (len(val) - 1) * 64 - 18, 1.6)
                      if k == 1 else
                      f'<path d="M{32 + sum(36 if ch.isascii() else 53 for ch in last) + 24} {vy + (len(val)-1)*64 - 34} l12 14 l-12 14" '
                      f'fill="none" stroke="{p["SUB"]}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
                yy = vy + (len(val) - 1) * 64 + 116
            if yy > 900:
                break
        return b
    if part == "a":
        secs = [("ビデオの記録", [("ファイル名の付け方", "リール・シーン・テイク", "chev"), ("保存先", "写真アプリ", "menu"),
                               ("プロキシを作る", True, "tog"), ("タイムコード", "通し", "menu"), ("スレートを記録に入れる", True, "tog")],
                 ["例：A002_S12_T03.mov。プロキシは 1080p の HEVC で、", "ファイルアプリの「しずかカメラ」に同じ名前で作ります。"]),
                ("構図の線", [("線の色", "白", "menu"), ("線の濃さ", 40, "slider")],
                 ["構図の線・枠・セーフエリアに効きます。"]),
                ("確認の表示", [("明るさの分布", "RGB", "menu"), ("偽色の凡例", True, "tog")],
                 ["偽色の色の意味は、プレビューの上に 1 行で出します。"])]
    else:
        secs = [("割り当てるボタン（プロ）", [("ボタン 1", "偽色", "menu"), ("ボタン 2", "白とびの縞", "menu"),
                                       ("ボタン 3", "撮る向きの固定", "menu")],
                 ["プレビューの右に縦に並びます。「なし」にすると出しません。"]),
                ("外のモニター", [("出すもの", "画と構図の線・枠", "menu"), ("録画中は赤い枠", True, "tog"),
                              ("iPhone の画面を暗くする", False, "tog")],
                 ["USB-C でモニターをつないだときだけ効きます。"]),
                ("Apple Watch", [("Apple Watch で操作", True, "tog")],
                 ["iPhone の近くで、端末どうしの通信だけを使います。", "インターネットは使いません。しずかカメラを",
                  "開いているあいだだけ動きます。"])]
    y = 128
    for title, rows, foot in secs:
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
            elif kind == "menu":
                b += T(382, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM) + arrows(392, ry + 26)
            elif kind == "slider":
                x0, x1 = 128, 352
                xk = x0 + (x1 - x0) * (val - 25) / 75
                b += f'<line x1="{x0}" y1="{ry+26}" x2="{x1}" y2="{ry+26}" stroke="{p["OFFT"]}" stroke-width="4" stroke-linecap="round"/>'
                b += f'<line x1="{x0}" y1="{ry+26}" x2="{xk:.1f}" y2="{ry+26}" stroke="{p["ACC"]}" stroke-width="4" stroke-linecap="round"/>'
                b += f'<circle cx="{xk:.1f}" cy="{ry+26}" r="12" fill="#FFFFFF" stroke="{p["SEP"]}" stroke-width="0.8"/>'
                b += T(408, ry + 32, f"{val}%", 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
            else:
                b += T(388, ry + 32, val, 17, p["SUB"], 400, "end", bg=p["CELL"], font=NUM)
                b += f'<path d="M400 {ry+20} l6 6 l-6 6" fill="none" stroke="{p["SUB"]}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
        y += len(rows) * 52
        for k, ln in enumerate(foot):
            b += T(32, y + 22 + k * 18, ln, 13, p["SUB"], 400, bg=p["BG"])
        y += 12 + 18 * len(foot) + 14
    return b


# ---- Apple Watch（watch-ultra、黒地。F36）----
WW, WH = 211, 257


def watch_screen(state):
    """state: ready（待機）/ rec（録画中）/ off（iPhone のしずかカメラが開いていない）"""
    b = ""
    if state == "off":
        b += f'<rect x="{WW/2-14}" y="62" width="28" height="48" rx="7" fill="none" stroke="{INK}" stroke-width="2.2"/>'
        b += f'<rect x="{WW/2-5}" y="66" width="10" height="3" rx="1.5" fill="{INK}"/>'
        for k, ln in enumerate(["iPhone で", "しずかカメラを", "開いてください"]):
            b += T(WW / 2, 140 + k * 22, ln, 17, INK, 600, "middle")
        for k, ln in enumerate(["近くの通信だけを使います"]):
            b += T(WW / 2, 222 + k * 18, ln, 13, DIM, 400, "middle")
        return doc(WW, WH, GROUND, b, "Apple Watch しずかカメラ（つながっていない）", home=False)
    rec = state == "rec"
    if rec:
        b += f'<rect x="{WW/2-50}" y="12" width="100" height="28" rx="14" fill="{REC}"/>'
        b += T(WW / 2, 32, "00:03:12", 15, INK, 600, "middle", bg=REC, font=NUM)
    else:
        b += ic_silent(14, 20) + T(40, 34, "無音", 13, INK, 600)
        b += T(WW - 14, 34, "21:14", 15, INK, 600, "end", font=NUM)
    px, py, pw, ph = 12, 48, WW - 24, 118
    b += f'<defs><clipPath id="wp{state}"><rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="14"/></clipPath></defs>'
    b += f'<g clip-path="url(#wp{state})"><g transform="translate(-55 {py - 348}) scale(0.7)">{scene(0, 106, 440, 782, "w" + state)}</g></g>'
    if rec:
        b += f'<rect x="{px+1}" y="{py+1}" width="{pw-2}" height="{ph-2}" rx="13" fill="none" stroke="{REC}" stroke-width="2"/>'
        b += T(WW / 2, py + ph + 22, "TC 01:02:13:08", 13, INK, 600, "middle", font=NUM)
    else:
        b += T(WW / 2, py + ph + 22, "ビデオ・4K 24 HDR", 13, DIM, 500, "middle", font=NUM)
    cy = 222
    if rec:
        b += f'<circle cx="{WW/2}" cy="{cy}" r="26" fill="none" stroke="{INK}" stroke-width="3"/>'
        b += f'<rect x="{WW/2-10}" y="{cy-10}" width="20" height="20" rx="4" fill="{REC}"/>'
        b += round_btn(36, cy, ic_star(36, cy, INK, r=8, fill=False), r=20)
    else:
        b += f'<circle cx="{WW/2}" cy="{cy}" r="26" fill="none" stroke="{INK}" stroke-width="3"/><circle cx="{WW/2}" cy="{cy}" r="21" fill="{REC}"/>'
        b += round_btn(36, cy, T(36, cy + 5, "1×", 14, INK, 700, "middle", bg=SURF, font=NUM), r=20)
        b += round_btn(WW - 36, cy, ic_flip(WW - 36, cy), r=20)
    return doc(WW, WH, GROUND, b, "Apple Watch しずかカメラ" + ("（録画中）" if rec else ""), home=False)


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
        bg = p["PHOTO_BG"] if name.startswith("S-06") else sheet_pal(m)["BG"] if name.startswith(("S-07", "S-09", "S-10", "S-12")) else p["BG"]
        write(f"iphone-large-{name}-{m}.svg", doc(W, H, bg, fn(m, **kw), name, island=ISLAND, home_fill=p["LABEL"]))


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["overview"]:   # PNG を書き出したあとで、まとめの画像を作る
        overview()
        sys.exit(0)
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("*.svg"):
        f.unlink()
    for st in ["", "r45", "r11", "r169", "hud", "hud24", "portrait", "lock", "qr", "timer", "burst", "empty", "ax5", "noperm"]:
        cam("S-01" + (f"-{st}" if st else ""), camera_photo(st))
    for st in ["", "hud", "rec", "rec-hud", "warn", "slow", "spatial", "dual", "dual-rec"]:
        cam("S-02" + (f"-{st}" if st else ""), camera_video(st))
    # LUT はプロのときだけ（2026-12-11 決定）。LUT の帯・当てた形はプロのオン（案 A）で描く
    for st in ["lut", "luton"]:
        cam(f"S-01-{st}", camera_pro_a(GL, st))
    cam("S-02-luton", camera_pro_video("luton"))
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
    # F32 構図の線と枠（docs/06 §3.4）
    for st in ["golden", "spiral", "radial", "r45"]:
        cam(f"S-01-guide-{st}", camera_guides(st))
    sys_screen("S-12", guide_settings)
    sys_screen("S-12-frames", guide_settings, part="frames")
    sys_screen("S-12-ax5", guide_settings, ax5=True)
    # F21〜F25 プロの見本 3 案（承認待ち）。カメラ画面は外観に依存しない（1 枚）
    for opt in "abc":
        for st in ["off", "", "ss", "view"]:
            cam(f"S-01-pro-{opt}" + (f"-{st}" if st else ""), camera_pro(opt, st or "on"))
    # プロ 案 A の続き（2026-12-11 決定）。写真の操作の帯・レンズ・ビデオ・設定・狭い画面・Duo
    for st in ["lens", "iso", "wb", "focus", "ev", "meter"]:
        cam(f"S-01-pro-a-{st}", camera_pro_a(GL, st))
    for st in ["angle", "log", "log-lut", "rec", "zebra"]:
        cam(f"S-02-pro-a" + ("" if st == "angle" else f"-{st}"), camera_pro_video(st))
    sys_screen("S-07-pro", settings_pro)
    sys_screen("S-07-pro-ax5", settings_pro, ax5=True)
    for st in ["", "wb"]:
        nm = "S-01-pro-a" + (f"-{st}" if st else "")
        write(f"iphone-small-{nm}.svg", doc(GS["W"], GS["H"], GROUND, camera_pro_a(GS, st or "on"), nm, island=GS["island"]))
    write("iphone-duo-inner-landscape-S-01-pro-a.svg", duo_inner_pro())
    write("iphone-duo-inner-landscape-S-01-pro-a-folded.svg", duo_inner_pro(True))
    # F33〜F36 プロの追加（docs/06 §3.5。design-spec §10）
    cam("S-03-video-pro", format_sheet_pro("top"))
    cam("S-03-video-pro-more", format_sheet_pro("more"))
    cam("S-03-audio", audio_sheet())
    cam("S-03-slate", slate_sheet())
    cam("S-03-slate-kb", slate_sheet(kb=True))
    cam("S-03-preset", preset_sheet())
    cam("S-03-preset-save", preset_sheet(save=True))
    for st in ["ev3", "rgb", "aperture"]:
        cam(f"S-01-pro-x-{st}", camera_pro_x_photo(st))
    for st in ["base", "dim", "false", "safe", "rack", "audio", "tc", "tc-rec", "anam", "opengate", "hdmi"]:
        cam("S-02-pro-x" + ("" if st == "base" else f"-{st}"), camera_pro_x_video(st))
    cam("S-02-timelapse", camera_timelapse("tl"))
    cam("S-02-timelapse-rec", camera_timelapse("tl-rec"))
    sys_screen("S-07-pro-x", settings_pro_x)
    sys_screen("S-07-pro-x-more", settings_pro_x, part="b")
    sys_screen("S-07-pro-x-ax5", settings_pro_x, ax5=True)
    for st in ["ready", "rec", "off"]:
        write(f"watch-ultra-W-01" + ("" if st == "ready" else f"-{st}") + ".svg", watch_screen(st))
    write("iphone-duo-outer-S-01.svg", duo_outer())
    write("iphone-duo-inner-landscape-S-01.svg", duo_inner())
    write("iphone-duo-inner-S-01.svg", duo_inner_portrait())
    write("iphone-duo-inner-S-01-folded.svg", duo_inner_portrait(True))
    write("iphone-duo-inner-landscape-S-01-folded.svg", duo_inner(True))
    write("ipad-landscape-S-01.svg", ipad_landscape())
    write("ipad-narrow-S-01.svg", ipad_narrow())
    print("built", len(list(OUT.glob("*.svg"))))

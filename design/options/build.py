#!/usr/bin/env python3
"""しずかカメラ Phase 0.5 — カメラ画面の 3 案（iPhone 17 Pro Max = iphone-large 440×956pt）。

案ごとに「ふだん（写真モード）」と「注意が必要なとき（録画中・空き容量が少ない）」を描く。
カメラ画面はシステムの外観にかかわらず暗い画面で描く（写真を正しい明るさで見るため）。
light と dark は同じ内容になる（check_mocks.py の対の確認のために両方を書き出す）。

プレビューの中身は図形で描いた架空の場面（眠っている猫のいる部屋）。実在の写真は使わない。
実行: python3 design/options/build.py && python3 <SKILL>/scripts/export_png.py design/options/<案>
"""
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent
W, H = 440, 956
FONT = "-apple-system, 'SF Pro Text', 'Inter', 'Hiragino Sans', 'Noto Sans CJK JP', sans-serif"
NUM = "-apple-system, 'SF Pro Display', 'Inter Display', 'Inter', 'Noto Sans CJK JP', sans-serif"

# 色の決まり：ふだんは無色（地・文字・補足の 3 色）。色は人が手を出す必要があるときだけ。
INK = "#FFFFFF"        # 文字・線
DIM = "#A1A1A6"        # 補足の文字（黒地で 7.4:1）
FAINT = "#5A5A5E"      # 区切り線
GROUND = "#000000"     # 地
SURF = "#1C1C1E"       # 面（ボタンの地）
REC = "#FF453A"        # 録画中（システムの赤・ダーク）
WARN = "#FFB340"       # 注意（システムのオレンジに近い琥珀）
SCRIM = "#141210"      # プレビューの上に文字を置くときの下敷き（合成色の目安）


def T(x, y, s, size, fill=INK, weight=400, anchor="start", bg=GROUND, font=FONT, ls=None):
    l = f' letter-spacing="{ls}"' if ls is not None else ""
    return (f'<text x="{x}" y="{y}" font-family="{font}" font-size="{size}" font-weight="{weight}" '
            f'fill="{fill}" text-anchor="{anchor}" data-bg="{bg}"{l}>{escape(s)}</text>')


def svg(body, name):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
            f'data-bg="{GROUND}"><title>{escape(name)}</title>'
            f'<rect width="{W}" height="{H}" fill="{GROUND}"/>{body}'
            # Dynamic Island と ホームインジケータ（ハードウェア・システムの描画）
            f'<rect x="157" y="11" width="126" height="37" rx="18.5" fill="#000"/>'
            f'<rect x="153" y="941" width="134" height="5" rx="2.5" fill="{INK}"/></svg>')


# ---------- プレビューの場面（図形だけ） ----------

def scene(x, y, w, h, uid):
    """薄暗い寝室。右上に読書灯、手前に毛布の上で丸くなって眠る猫。"""
    cx, cy = x + w * 0.52, y + h * 0.63
    return f'''
<defs>
  <linearGradient id="wall{uid}" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#2B2420"/><stop offset="0.62" stop-color="#1D1815"/><stop offset="1" stop-color="#120E0C"/>
  </linearGradient>
  <radialGradient id="lamp{uid}" cx="{x + w*0.80}" cy="{y + h*0.18}" r="{w*0.62}" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#E8A866" stop-opacity="0.55"/><stop offset="0.35" stop-color="#B06F3A" stop-opacity="0.22"/>
    <stop offset="1" stop-color="#B06F3A" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="blanket{uid}" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#5D4E44"/><stop offset="1" stop-color="#2A221D"/>
  </linearGradient>
  <radialGradient id="cat{uid}" cx="{cx - 30}" cy="{cy - 40}" r="{w*0.34}" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#B89A80"/><stop offset="1" stop-color="#5E4A3C"/>
  </radialGradient>
  <clipPath id="clip{uid}"><rect x="{x}" y="{y}" width="{w}" height="{h}"/></clipPath>
</defs>
<g clip-path="url(#clip{uid})">
  <rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#wall{uid})"/>
  <rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#lamp{uid})"/>
  <circle cx="{x + w*0.80}" cy="{y + h*0.18}" r="9" fill="#FFE2B8" opacity="0.9"/>
  <circle cx="{x + w*0.80}" cy="{y + h*0.18}" r="26" fill="#FFD29A" opacity="0.18"/>
  <circle cx="{x + w*0.14}" cy="{y + h*0.26}" r="18" fill="#E8A866" opacity="0.10"/>
  <circle cx="{x + w*0.25}" cy="{y + h*0.15}" r="11" fill="#E8A866" opacity="0.08"/>
  <path d="M{x} {y + h*0.70} C {x + w*0.3} {y + h*0.58}, {x + w*0.7} {y + h*0.60}, {x + w} {y + h*0.66} L {x + w} {y + h} L {x} {y + h} Z" fill="url(#blanket{uid})"/>
  <path d="M{x} {y + h*0.86} C {x + w*0.35} {y + h*0.80}, {x + w*0.6} {y + h*0.90}, {x + w} {y + h*0.84}" fill="none" stroke="#6E5D51" stroke-width="2" opacity="0.5"/>
  <ellipse cx="{cx}" cy="{cy}" rx="{w*0.24}" ry="{h*0.085}" fill="url(#cat{uid})"/>
  <circle cx="{cx - w*0.19}" cy="{cy - h*0.035}" r="{w*0.075}" fill="url(#cat{uid})"/>
  <path d="M{cx - w*0.245} {cy - h*0.07} l {w*0.025} {-h*0.05} l {w*0.035} {h*0.035} Z" fill="#9C8169"/>
  <path d="M{cx - w*0.165} {cy - h*0.085} l {w*0.035} {-h*0.04} l {w*0.02} {h*0.05} Z" fill="#9C8169"/>
  <path d="M{cx - w*0.215} {cy - h*0.03} q 6 4 12 0 M{cx - w*0.175} {cy - h*0.03} q 6 4 12 0" stroke="#3A2D24" stroke-width="1.6" fill="none" stroke-linecap="round"/>
  <path d="M{cx + w*0.20} {cy + h*0.02} C {cx + w*0.30} {cy + h*0.05}, {cx + w*0.10} {cy + h*0.11}, {cx - w*0.05} {cy + h*0.08}" stroke="#7A6352" stroke-width="{w*0.04}" fill="none" stroke-linecap="round"/>
</g>'''


def grid(x, y, w, h, op=0.22):
    s = ""
    for i in (1, 2):
        s += f'<line x1="{x + w*i/3}" y1="{y}" x2="{x + w*i/3}" y2="{y + h}" stroke="{INK}" stroke-opacity="{op}" stroke-width="1"/>'
        s += f'<line x1="{x}" y1="{y + h*i/3}" x2="{x + w}" y2="{y + h*i/3}" stroke="{INK}" stroke-opacity="{op}" stroke-width="1"/>'
    return s


# ---------- 記号（SF Symbols の代わりの線画。実装では SF Symbols を使う） ----------

def ic_silent(x, y, c=INK, s=1.0):
    """speaker.slash：スピーカーに斜線。"""
    return (f'<g transform="translate({x},{y}) scale({s})" fill="none" stroke="{c}" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round">'
            f'<path d="M1 6h4l5-4v14l-5-4H1z" fill="{c}" stroke="none"/><path d="M13 4l8 10"/></g>')


def ic_gear(cx, cy, c=INK):
    teeth = "".join(f'<rect x="{cx-1.6}" y="{cy-11}" width="3.2" height="5" rx="1" transform="rotate({a} {cx} {cy})" fill="{c}"/>' for a in range(0, 360, 45))
    return f'{teeth}<circle cx="{cx}" cy="{cy}" r="7.2" fill="none" stroke="{c}" stroke-width="2.2"/><circle cx="{cx}" cy="{cy}" r="2.4" fill="{c}"/>'


def ic_flip(cx, cy, c=INK):
    return (f'<g fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="M{cx-9} {cy-2} a9 9 0 0 1 16 -4"/><path d="M{cx+9} {cy+2} a9 9 0 0 1 -16 4"/>'
            f'<path d="M{cx+8} {cy-11} l-1 5 l-5 -1"/><path d="M{cx-8} {cy+11} l1 -5 l5 1"/></g>')


def ic_warn(x, y, c=WARN):
    """exclamationmark.triangle（形でも注意を伝える）。"""
    return (f'<path d="M{x+8} {y} L{x+16} {y+14} L{x} {y+14} Z" fill="{c}"/>'
            f'<rect x="{x+7}" y="{y+4.5}" width="2" height="5" rx="1" fill="#000"/><circle cx="{x+8}" cy="{y+11.5}" r="1.1" fill="#000"/>')


def ic_level(cx, cy, w=64):
    return (f'<line x1="{cx - w/2}" y1="{cy}" x2="{cx - 8}" y2="{cy}" stroke="{INK}" stroke-width="1.5" stroke-opacity="0.9"/>'
            f'<line x1="{cx + 8}" y1="{cy}" x2="{cx + w/2}" y2="{cy}" stroke="{INK}" stroke-width="1.5" stroke-opacity="0.9"/>'
            f'<circle cx="{cx}" cy="{cy}" r="2" fill="{INK}"/>')


def thumb(x, y, s=48, r=10, uid="t"):
    return (f'<defs><linearGradient id="th{uid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7B6656"/>'
            f'<stop offset="1" stop-color="#2E2520"/></linearGradient></defs>'
            f'<rect x="{x}" y="{y}" width="{s}" height="{s}" rx="{r}" fill="url(#th{uid})" stroke="{INK}" stroke-opacity="0.85" stroke-width="1.5"/>')


def shutter(cx, cy, rec=False, r=39):
    ring = f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="{INK}" stroke-width="4"/>'
    if rec:
        return ring + f'<rect x="{cx-14}" y="{cy-14}" width="28" height="28" rx="6" fill="{REC}"/>'
    return ring + f'<circle cx="{cx}" cy="{cy}" r="{r-7}" fill="{INK}"/>'


# ============================================================
# 案 A「ファインダー」：プレビューが主役。操作は下に 1 列ずつ。何も足さない。
# ============================================================

def option_a(state):
    px, py, pw, ph = 0, 112, 440, 587   # 4:3（写真）
    rec = state == "rec"
    b = ""
    if rec:  # 動画は 16:9 にして上下を黒く
        ph2 = 440 * 16 / 9
        py2 = 112 + (587 - 587) / 2
        b += scene(0, 70, 440, 782, "a")
    else:
        b += scene(px, py, pw, ph, "a") + grid(px, py, pw, ph)
    b += ic_level(220, 405 if not rec else 461)

    # 上の 1 行（Safe Area の下）：左に無音の印、中央に記録形式、右に設定
    if rec:
        b += f'<rect x="0" y="54" width="440" height="52" fill="#000" fill-opacity="0.0"/>'
        b += f'<rect x="150" y="62" width="140" height="34" rx="17" fill="{REC}"/>'
        b += T(220, 85, "00:12:48", 17, INK, 600, "middle", bg=REC, font=NUM)
        b += f'<rect x="16" y="112" width="408" height="44" rx="22" fill="#2A2116"/>'
        b += ic_warn(34, 126) + T(60, 140, "空き容量が少なくなっています　残り約 14 分", 15, WARN, 600, bg="#2A2116")
    else:
        b += ic_silent(22, 70) + T(50, 85, "無音", 15, INK, 600)
        b += f'<rect x="168" y="62" width="104" height="34" rx="17" fill="{SURF}"/>'
        b += T(220, 85, "HEIF 48MP", 15, INK, 600, "middle", bg=SURF, font=NUM)
        b += f'<circle cx="404" cy="79" r="20" fill="{SURF}"/>' + ic_gear(404, 79)

    # 倍率（プレビューの下端に重ねる）
    zy = 660 if not rec else 752
    zs = [("0.5", False), ("1×", True), ("2", False), ("4", False)]
    gx = 220 - (len(zs) * 44 + (len(zs) - 1) * 6) / 2
    b += f'<rect x="{gx-6}" y="{zy-26}" width="{len(zs)*44 + (len(zs)-1)*6 + 12}" height="52" rx="26" fill="#0E0C0B"/>'
    for i, (z, on) in enumerate(zs):
        cx = gx + 22 + i * 50
        if on:
            b += f'<circle cx="{cx}" cy="{zy}" r="20" fill="{SURF}"/>'
        b += T(cx, zy + 5, z, 14 if on else 13, WARN if False else INK, 700 if on else 500, "middle",
               bg=SURF if on else "#0E0C0B", font=NUM)

    if not rec:
        # モード（文字だけ。選んでいるものは白、ほかは補足色）
        modes = ["スロー", "ビデオ", "写真", "ProRAW", "書類"]
        xs = [72, 140, 220, 300, 376]
        for m, x in zip(modes, xs):
            on = m == "写真"
            b += T(x, 742, m, 15, INK if on else DIM, 700 if on else 500, "middle")
        b += f'<circle cx="220" cy="756" r="2.5" fill="{INK}"/>'
    # シャッターの列
    b += thumb(40, 812, uid="a") + shutter(220, 836, rec) + f'<circle cx="376" cy="836" r="24" fill="{SURF}"/>' + ic_flip(376, 836)
    return b


# ============================================================
# 案 B「計器盤」：撮影の数値が主役。上下の帯にカメラの状態を並べ、プレビューは窓として中央に。
# ============================================================

def readout(x, label, value, vfill=INK, bg=GROUND, anchor="start"):
    return T(x, 74, label, 11, DIM, 500, anchor, bg=bg) + T(x, 96, value, 17, vfill, 600, anchor, bg=bg, font=NUM)


def option_b(state):
    rec = state == "rec"
    b = ""
    # 上の帯（4 つの数値）
    cols = [("ISO", "125"), ("シャッター", "1/60"), ("ホワイト", "4200K"), ("記録", "4K 120 HDR" if rec else "HEIF 48MP")]
    xs = [24, 104, 206, 310]
    for (l, v), x in zip(cols, xs):
        b += readout(x, l, v)
    b += f'<line x1="16" y1="110" x2="424" y2="110" stroke="{FAINT}" stroke-width="1"/>'
    # プレビューの窓
    px, py, pw, ph = 16, 122, 408, 544
    b += f'<rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="14" fill="#000"/>'
    b += f'<g>{scene(px, py, pw, ph, "b")}</g>'
    # 四隅のかぎ（窓の範囲）
    for (cx, cy, dx, dy) in [(px, py, 1, 1), (px + pw, py, -1, 1), (px, py + ph, 1, -1), (px + pw, py + ph, -1, -1)]:
        b += f'<path d="M{cx + 10*dx} {cy + 26*dy} V{cy + 10*dy} H{cx + 26*dx}" fill="none" stroke="{INK}" stroke-width="2" stroke-linecap="round"/>'
    b += ic_level(220, py + ph / 2, 80)
    # 小さなヒストグラム（左下）
    hx, hy = px + 14, py + ph - 52
    b += f'<rect x="{hx}" y="{hy}" width="96" height="38" rx="8" fill="#000" fill-opacity="0.55"/>'
    bars = [3, 6, 10, 16, 22, 26, 24, 18, 13, 9, 7, 5, 4, 3, 2, 2]
    for i, v in enumerate(bars):
        b += f'<rect x="{hx + 8 + i*5}" y="{hy + 32 - v}" width="4" height="{v}" fill="{INK}" fill-opacity="0.75"/>'

    # 下の帯：残り・無音・水平
    yb = py + ph + 34
    if rec:
        b += f'<circle cx="30" cy="{yb-5}" r="5" fill="{REC}"/>' + T(42, yb, "録画中 00:12:48", 15, INK, 600, font=NUM)
        b += ic_warn(234, yb - 14) + T(256, yb, "残り約 14 分", 15, WARN, 600)
        b += T(424, yb, "空きが少ない", 13, WARN, 500, "end")
    else:
        b += T(24, yb, "残り 2,418 枚", 15, INK, 600, font=NUM)
        b += ic_silent(196, yb - 14) + T(222, yb, "無音", 15, INK, 600)
        b += T(424, yb, "水平 0.3°", 15, DIM, 500, "end", font=NUM)
    b += f'<line x1="16" y1="{yb+18}" x2="424" y2="{yb+18}" stroke="{FAINT}" stroke-width="1"/>'

    # モード（区切られた文字の列）と倍率
    if not rec:
        my = yb + 56
        modes = ["写真", "ProRAW", "ビデオ", "スロー", "書類"]
        xs = [24, 84, 168, 236, 304]
        for m, x in zip(modes, xs):
            on = m == "写真"
            b += T(x, my, m, 15, INK if on else DIM, 700 if on else 500)
        b += f'<rect x="24" y="{my+9}" width="31" height="2" fill="{INK}"/>'
        b += T(404, my, "1×", 15, INK, 600, "end", font=NUM)
        b += f'<path d="M{410} {my-8} l5 5 l5 -5" fill="none" stroke="{INK}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>'
    b += thumb(36, 818, uid="b") + shutter(220, 842, rec) + f'<circle cx="382" cy="842" r="24" fill="{SURF}"/>' + ic_flip(382, 842)
    return b


# ============================================================
# 案 C「片手の弧」：シャッターと親指が主役。操作は親指の届く右下の弧に集め、画面の上は空ける。
# ============================================================

def option_c(state):
    rec = state == "rec"
    b = scene(0, 0, W, H, "c")
    # 下を少し暗くして操作の文字を読ませる（下敷き）
    b += ('<defs><linearGradient id="fadeC" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#000" stop-opacity="0"/>'
          '<stop offset="1" stop-color="#000" stop-opacity="0.78"/></linearGradient></defs>'
          f'<rect x="0" y="560" width="{W}" height="{H-560}" fill="url(#fadeC)"/>')
    if not rec:
        b += grid(0, 0, W, H, 0.16)
    b += ic_level(220, 478)
    # 上：左に無音、右は何も置かない（画面の上を空ける）
    if rec:
        b += f'<rect x="150" y="60" width="140" height="34" rx="17" fill="{REC}"/>' + T(220, 83, "00:12:48", 17, INK, 600, "middle", bg=REC, font=NUM)
        b += f'<rect x="24" y="106" width="392" height="44" rx="22" fill="#2A2116"/>'
        b += ic_warn(42, 120) + T(68, 134, "空き容量が少なくなっています　残り約 14 分", 15, WARN, 600, bg="#2A2116")
    else:
        b += f'<rect x="18" y="60" width="86" height="34" rx="17" fill="#0E0C0B"/>'
        b += ic_silent(30, 68) + T(56, 83, "無音", 15, INK, 600, bg="#0E0C0B")
    # 右下の弧：シャッターの周りに倍率、外側にモード
    sx, sy = 330, 816
    import math
    if not rec:
        zooms = [("0.5", 190), ("1×", 215), ("2", 240), ("4", 265)]
        for z, ang in zooms:
            a = math.radians(ang)
            zx, zy = sx + 88 * math.cos(a), sy + 88 * math.sin(a)
            on = z == "1×"
            b += f'<circle cx="{zx:.1f}" cy="{zy:.1f}" r="20" fill="{SURF if on else "#0E0C0B"}"/>'
            b += T(round(zx, 1), round(zy + 5, 1), z, 13, INK, 700 if on else 500, "middle", bg=SURF if on else "#0E0C0B", font=NUM)
        modes = [("書類", 196), ("写真", 219), ("ビデオ", 242), ("スロー", 265)]
        b += f'<path d="M{sx + 172*math.cos(math.radians(186)):.1f} {sy + 172*math.sin(math.radians(186)):.1f} A172 172 0 0 1 {sx + 172*math.cos(math.radians(280)):.1f} {sy + 172*math.sin(math.radians(280)):.1f}" fill="none" stroke="{INK}" stroke-opacity="0.18" stroke-width="1"/>'
        for m, ang in modes:
            a = math.radians(ang)
            mx, my = sx + 160 * math.cos(a), sy + 160 * math.sin(a)
            on = m == "写真"
            b += T(round(mx, 1), round(my + 5, 1), m, 15, INK if on else DIM, 700 if on else 500, "middle", bg="#0A0807")
        b += f'<circle cx="{sx + 142*math.cos(math.radians(219)):.1f}" cy="{sy + 142*math.sin(math.radians(219)):.1f}" r="2.5" fill="{INK}"/>'
    b += shutter(sx, sy, rec, r=44)
    # 左下：直近の写真と切り替え（親指から遠いので頻度の低いものだけ）
    b += thumb(28, 856, s=44, uid="c") + f'<circle cx="104" cy="878" r="22" fill="{SURF}"/>' + ic_flip(104, 878)
    if not rec:
        b += f'<circle cx="104" cy="814" r="22" fill="{SURF}"/>' + ic_gear(104, 814)
    return b


OPTIONS = {"A-viewfinder": option_a, "B-instrument": option_b, "C-thumb-arc": option_c}

if __name__ == "__main__":
    for key, fn in OPTIONS.items():
        out = ROOT / key
        out.mkdir(parents=True, exist_ok=True)
        for state, suffix in (("normal", ""), ("rec", "-rec")):
            body = fn(state)
            for mode in ("dark",):  # カメラ画面はシステムの外観にかかわらず暗い画面（ライトは作らない）
                (out / f"iphone-large-S-01{suffix}-{mode}.svg").write_text(svg(body, f"{key} {state}"), encoding="utf-8")
    print("built")

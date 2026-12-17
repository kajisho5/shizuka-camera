"""残りの見本の図（いまの本体 5・年代 6・ふつうのレンズ 5）を 1 つずつ描き分ける案。python3 -I build3.py
アプリの Canvas と同じ手順（四角・丸・線・グラデーション）だけで描く。位置は 112 のます目。"""
import math, pathlib
S = 112
def lin(i, c0, c1, vertical=True): return f'<linearGradient id="{i}" x1="0" y1="0" x2="{0 if vertical else 1}" y2="{1 if vertical else 0}"><stop offset="0" stop-color="{c0}"/><stop offset="1" stop-color="{c1}"/></linearGradient>'
def rad(i, c, o0, o1=0): return f'<radialGradient id="{i}"><stop offset="0" stop-color="{c}" stop-opacity="{o0}"/><stop offset="1" stop-color="{c}" stop-opacity="{o1}"/></radialGradient>'
R = lambda x, y, w, h, c, o=1: f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{c}" opacity="{o}"/>'
C = lambda x, y, r, c, o=1: f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}" opacity="{o}"/>'
E = lambda x, y, rx, ry, c, o=1: f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{c}" opacity="{o}"/>'
L = lambda x1, y1, x2, y2, c, w, o=1: f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{c}" stroke-width="{w}" opacity="{o}" stroke-linecap="round"/>'
RING = lambda x, y, r, c, w, o=1: f'<circle cx="{x}" cy="{y}" r="{r}" fill="none" stroke="{c}" stroke-width="{w}" opacity="{o}"/>'
VIG = lambda o: rad("vg", "#000", 0, o).replace('<stop offset="0"', '<stop offset=".45"') , 
def vig(o): return (f'<radialGradient id="vg" cx="50%" cy="50%" r="72%"><stop offset=".4" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity="{o}"/></radialGradient>', R(0, 0, S, S, "url(#vg)"))
def rnd(seed):
    while True:
        seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
        yield (seed >> 8 & 0xFFFF) / 65535
def grain(n, seed, o=.35, r=1.3):
    g = rnd(seed); return "".join(C(round(next(g) * S, 1), round(next(g) * S, 1), r, "#fff" if next(g) < .5 else "#000", o) for _ in range(n))

def skin():
    return lin("a", "#ffe3d3", "#f6b9a5") + rad("b", "#fff", .75) + rad("c", "#ff7f86", .6), R(0, 0, S, S, "url(#a)") + C(38, 36, 52, "url(#b)") + C(60, 66, 26, "#f8c9b4") + C(72, 72, 17, "url(#c)")
def press():
    o = R(0, 0, S, S, "#f2f2ee")
    for j in range(9):
        for i in range(9):
            x, y = 6 + i * 12.5 + (6.25 if j % 2 else 0), 6 + j * 12.5; t = min(1, max(0, (x + y) / 224))
            o += C(round(x, 1), y, round(.8 + 5.6 * t, 2), "#111")
    return "", o
def sky():
    return lin("a", "#2f7fe0", "#a9d6ff"), R(0, 0, S, S, "url(#a)") + E(56, 122, 84, 34, "#3fa05a") + C(38, 52, 14, "#fff") + C(54, 44, 18, "#fff") + C(70, 53, 13, "#fff") + R(38, 52, 32, 14, "#fff")
def deep():
    d, v = vig(.7); return d, R(0, 0, S, S, "#120c18") + C(42, 44, 27, "#8c1238", .92) + C(72, 50, 27, "#0d5a63", .92) + C(56, 74, 27, "#2b2a7a", .92) + v
def grainy():
    return "", R(0, 0, S, S, "#cfc3aa") + C(74, 38, 15, "#e9a96a") + f'<path d="M 0 78 Q 30 54 62 74 Q 90 90 112 66 V 112 H 0 Z" fill="#8f9a78"/>' + grain(70, 7, .4, 1.5)
def era60():
    d, v = vig(.85); return d + rad("a", "#f0dcae", .9), R(0, 0, S, S, "#c39f6c") + C(56, 56, 58, "url(#a)") + L(31, 0, 30, 112, "#fff", 1.2, .55) + L(82, 0, 83, 112, "#fff", .8, .4) + grain(40, 3, .35, 1.6) + v
def era70():
    return "", R(0, 0, S, S, "#f3e2bd") + "".join(C(0, 112, r, c) for r, c in ((104, "#7a4a1e"), (84, "#c9651b"), (64, "#e8922a"), (44, "#f2c14e"), (24, "#f3e2bd")))
def era80():
    o = R(0, 0, S, S, "url(#a)") + C(56, 50, 29, "url(#b)")
    for y, h in ((52, 3), (60, 4), (69, 5)): o += R(20, y, 72, h, "#2a1050")
    o += R(0, 79, S, 33, "#150a30") + L(0, 79, 112, 79, "#ff4fd8", 2)
    for x in (-40, -4, 28, 56, 84, 116, 152): o += L(56, 79, x, 112, "#ff4fd8", 1.4, .9)
    for y in (88, 99): o += L(0, y, 112, y, "#ff4fd8", 1.4, .9)
    return lin("a", "#1b1040", "#4a1466") + lin("b", "#ffd23f", "#ff3d7f"), o
def era90():
    d, v = vig(.75); o = R(0, 0, S, S, "#5f8a62") + C(56, 48, 46, "url(#a)") + v
    for x in (64, 76, 88): o += R(x, 88, 8, 12, "#ff8a1f")
    o += R(57, 88, 3, 5, "#ff8a1f")
    return d + rad("a", "#fff", .95), o
def heisei():
    o = R(0, 0, S, S, "url(#a)") + C(80, 32, 17, "#fff") + R(0, 80, S, 32, "#24405c") + f'<path d="M 0 80 L 26 58 L 44 74 L 62 62 L 86 80 Z" fill="#24405c"/>'
    for k in range(1, 14): o += L(k * 8, 0, k * 8, 112, "#000", .8, .16) + L(0, k * 8, 112, k * 8, "#000", .8, .16)
    g = "#37e04a"
    for sx, sy in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        x, y = 56 - sx * 20, 52 - sy * 15; o += L(x, y, x + sx * 9, y, g, 2.6) + L(x, y, x, y + sy * 9, g, 2.6)
    return lin("a", "#6fa8ea", "#d6e8fa"), o
KEITAI = ["#7f9fc4", "#89a8cb", "#94b0d0", "#9db7d4", "#a6bdd6", "#aec3d9",
          "#8eaccf", "#98b4d3", "#a2bbd7", "#b0c4da", "#e8d98a", "#b6c8da",
          "#a0b9d4", "#aac0d7", "#b3c6da", "#bccbdb", "#c2cfdc", "#c6d1dc",
          "#6f9470", "#7b9d78", "#a9bfc4", "#b2c5c9", "#7fa07a", "#6c9069",
          "#5c8560", "#668c66", "#73966f", "#6a8f68", "#5f8862", "#55805b",
          "#8a7a5c", "#94835f", "#8f7e5d", "#99875f", "#8c7c5b", "#857657"]
def keitai():
    c = S / 6; return "", "".join(R(round((k % 6) * c, 2), round((k // 6) * c, 2), round(c + .3, 2), round(c + .3, 2), col) for k, col in enumerate(KEITAI))
BG = "#1c1c1f"
def street35():
    d, v = vig(.45); t = "#ffc56b"; o = R(0, 0, S, S, BG) + L(0, 52, 112, 52, "#fff", 1, .25) + L(56, 52, 8, 112, "#fff", 2, .6) + L(56, 52, 104, 112, "#fff", 2, .6) + L(56, 60, 56, 70, "#fff", 2, .6) + L(56, 80, 56, 98, "#fff", 3, .6)
    for x, y, r in ((16, 40, 7), (30, 32, 6), (43, 26, 5), (69, 26, 5), (82, 32, 6), (96, 40, 7)): o += C(x, y, r, t, .75)
    return d, o + v
def fast50():
    t = "#7fd0ff"; return "", R(0, 0, S, S, BG) + C(38, 44, 31, t, .34) + C(78, 68, 25, t, .30) + C(74, 28, 14, t, .30) + C(56, 60, 5, "#fff") + RING(56, 60, 10, "#fff", 1.6, .8)
def soft():
    return rad("a", "#ff9fba", .75) + rad("b", "#fff", .6), R(0, 0, S, S, BG) + C(56, 52, 56, "url(#a)") + E(56, 98, 32, 24, "#2a2a30") + C(56, 46, 15, "#2a2a30") + RING(56, 46, 15, "#ffe3ec", 1.6, .7)
def vintage():
    d, v = vig(.9); o = R(0, 0, S, S, "#2a2018")
    for x, y, r in ((40, 44, 19), (74, 62, 15), (66, 28, 11)):
        o += RING(x - 2, y, r, "#ff5a4a", 2.2, .8) + RING(x + 2, y, r, "#4ad8ff", 2.2, .8) + RING(x, y, r, "#ffe9c4", 2.2, .95) + C(x, y, r, "#ffe9c4", .14)
    return d, o + v
def cinema():
    o = R(0, 0, S, S, BG)
    for x, y, k in ((36, 60, 1), (70, 70, .85), (62, 34, .65)): o += E(x, y, 10 * k, 18 * k, "#ffb86b", .55)
    return "", o + R(0, 44, S, 9, "#5fb0ff", .28) + R(0, 47.5, S, 2, "#8fcaff") + C(84, 48.5, 4, "#fff") + R(0, 0, S, 13, "#000") + R(0, 99, S, 13, "#000")

import re
def wrap(fn):
    d, b = fn(); pre = fn.__name__ + "-"   # 同じページに並べても色の名前がぶつからないようにする
    d = re.sub(r'id="(\w+)"', lambda m: f'id="{pre}{m.group(1)}"', d); b = re.sub(r'url\(#(\w+)\)', lambda m: f'url(#{pre}{m.group(1)})', b)
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><defs>{d}<clipPath id="{pre}cp"><rect width="{S}" height="{S}" rx="22"/></clipPath></defs><g clip-path="url(#{pre}cp)">{b}</g></svg>'
rows = [("本体（いま）", [(skin, "ふんわり肌色"), (press, "硬めの報道"), (sky, "澄んだ青空"), (deep, "深みの色"), (grainy, "粒のフィルム")]),
        ("本体（年代）", [(era60, "60年代風"), (era70, "70年代風"), (era80, "80年代風"), (era90, "90年代風"), (heisei, "平成デジカメ風"), (keitai, "ガラケー風")]),
        ("レンズ（ふつう）", [(street35, "35mm 街角風"), (fast50, "50mm F1.4 風"), (soft, "やわらか人物風"), (vintage, "昔のレンズ風"), (cinema, "映画風ボケ")])]
html = '<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#0b0b0d;color:#f2f2f2;font-family:"Noto Sans CJK JP",sans-serif;padding:28px;width:1064px}h1{font-size:26px;margin:0 0 6px}h2{font-size:19px;margin:26px 0 10px;color:#ffd08a}.r{display:flex;gap:14px;align-items:flex-end}.i{width:118px;text-align:center;font-size:13px;line-height:1.3}.i svg{width:112px;height:112px;display:block;margin:0 auto 6px}.sm{margin-top:10px}.sm svg{width:52px;height:52px}.xs svg{width:28px;height:28px}.n{color:#9a9aa2;font-size:13px;margin:8px 0 0}</style><h1>「写り」の見本の図（残りの 16 個）</h1><p class="n">上から、2 倍・帯の大きさ（52pt）・一覧の大きさ（28pt）</p>'
for title, items in rows:
    svgs = [(wrap(f), n) for f, n in items]
    html += f"<h2>{title}</h2><div class='r'>" + "".join(f"<div class='i'>{s}{n}</div>" for s, n in svgs) + "</div>" + "".join(f"<div class='r sm {c}'>" + "".join(f"<div class='i'>{s}</div>" for s, _ in svgs) + "</div>" for c in ("", "xs"))
(pathlib.Path(__file__).parent / "sheet3.html").write_text(html); print("ok")

"""個性を持たせた見本（アプリの Canvas と同じ手順で描く）。python3 -I build2.py"""
import math, sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import build as B
S = 112
def wrap(body, defs=""): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><defs>{defs}</defs><rect width="{S}" height="{S}" rx="22" fill="#1c1c1f"/>{body}</svg>'

# ---- フィルム：ラベルの柄を 1 つずつ変える（缶の胴は x24 y26 w46 h68） ----
def label(i):
    X, Y, W, H = 24, 26, 46, 68
    r = lambda x, y, w, h, c, o=1: f'<rect x="{X + x}" y="{Y + y}" width="{w}" height="{h}" fill="{c}" opacity="{o}"/>'
    c = lambda x, y, rr, col, o=1: f'<circle cx="{X + x}" cy="{Y + y}" r="{rr}" fill="{col}" opacity="{o}"/>'
    if i == 0:   # 自然ネガ：生成りに、丘と小さな日
        return r(0, 0, W, H, "#ecdfc8") + c(30, 24, 7, "#e58a4a") + f'<path d="M {X} {Y + 50} Q {X + 16} {Y + 34} {X + 30} {Y + 46} T {X + W} {Y + 40} V {Y + H} H {X} Z" fill="#7fa07a"/>'
    if i == 1:   # 暖色ネガ：夕焼けと沈む日
        return (f'<rect x="{X}" y="{Y}" width="{W}" height="{H}" fill="url(#warm)"/>' + c(23, 42, 15, "#ffe6a8") + r(0, 42, W, 26, "#9c2f2a")
                + r(6, 48, 34, 2.5, "#ffe6a8", .7) + r(12, 55, 22, 2.5, "#ffe6a8", .45))
    if i == 2:   # 高感度ネガ：夜の藍に粒
        dots = [(6, 8, 1.6), (18, 5, 1.1), (33, 9, 1.8), (41, 18, 1.2), (10, 22, 1.3), (25, 19, 2.0), (37, 30, 1.4), (7, 36, 1.9), (20, 34, 1.1), (30, 42, 1.6), (41, 46, 1.2), (13, 48, 1.5), (24, 54, 1.2), (36, 58, 1.8), (8, 60, 1.2)]
        return r(0, 0, W, H, "#1c2148") + "".join(c(x, y, q, "#fff", .9) for x, y, q in dots) + r(0, 28, W, 6, "#f2b23a")
    if i == 3:   # 映画ネガ：暗い青緑に、赤くにじむ光
        return (r(0, 0, W, H, "#0e3a40") + r(0, 8, W, 2, "#e9e2d0") + r(0, 58, W, 2, "#e9e2d0")
                + f'<circle cx="{X + 23}" cy="{Y + 33}" r="17" fill="url(#halo)"/>' + c(23, 33, 3.2, "#fff"))
    if i == 4:   # 鮮やかポジ：濃い 3 色の帯
        return r(0, 0, W, 23, "#1848d8") + r(0, 23, W, 22, "#e0218a") + r(0, 45, W, 23, "#ff7a1a") + r(0, 22, W, 1.5, "#fff") + r(0, 44.5, W, 1.5, "#fff")
    if i == 5:   # 自然ポジ：淡い空色に細い 3 本線
        return r(0, 0, W, H, "#dfeaf2") + r(8, 25, 30, 3.5, "#5aa0d8") + r(8, 32, 30, 3.5, "#6fae7a") + r(8, 39, 30, 3.5, "#d9a56a")
    if i == 6:   # 白黒：灰色の段
        g = ["#ececec", "#bdbdbd", "#8c8c8c", "#5c5c5c", "#303030"]
        return "".join(r(0, j * 13.6, W, 13.7, col) for j, col in enumerate(g))
    # 硬調白黒：白と黒の斜め割り
    return r(0, 0, W, H, "#f4f4f4") + f'<path d="M {X + W} {Y} V {Y + H} H {X} Z" fill="#0b0b0c"/>'
def can(i):
    f = B.FILM[i]; base = B.hexc(B.base(f)); dark = i == 3
    m0, m1, m2 = ("#3a3a3e", "#77777d", "#232326") if dark else ("#8d8d93", "#f1f1f3", "#6d6d73")
    defs = (f'<linearGradient id="m" x1="0" x2="1"><stop offset="0" stop-color="{m0}"/><stop offset=".35" stop-color="{m1}"/><stop offset="1" stop-color="{m2}"/></linearGradient>'
            '<linearGradient id="s" x1="0" x2="1"><stop offset="0" stop-color="#000" stop-opacity=".35"/><stop offset=".35" stop-color="#fff" stop-opacity=".18"/><stop offset="1" stop-color="#000" stop-opacity=".4"/></linearGradient>'
            '<linearGradient id="warm" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f7b54a"/><stop offset="1" stop-color="#d9523a"/></linearGradient>'
            '<radialGradient id="halo"><stop offset="0" stop-color="#ff3b2f" stop-opacity=".95"/><stop offset="1" stop-color="#ff3b2f" stop-opacity="0"/></radialGradient>')
    hole = "#77777a" if f[1] == "pos" else "#1c1c1f"
    body = (f'<rect x="62" y="40" width="40" height="46" fill="{base}"/>' + "".join(f'<rect x="{x}" y="{y}" width="7" height="5" rx="1" fill="{hole}"/>' for y in (44, 77) for x in (70, 82, 94))
            + '<rect x="40" y="10" width="14" height="10" rx="2" fill="url(#m)"/>' + label(i) + '<rect x="24" y="26" width="46" height="68" fill="url(#s)"/>'
            + '<rect x="22" y="18" width="50" height="8" rx="3" fill="url(#m)"/><rect x="22" y="92" width="50" height="8" rx="3" fill="url(#m)"/>')
    return wrap(body, defs)

# ---- レンズ：色と、うしろにそのレンズらしいボケ ----
TINT = {"gauss50": "#6fd8ff", "triplet50": "#ffc46b", "petzval85": "#ff8fb8", "tele85": "#9fe38a", "retro28": "#b79bff"}
def poly(cx, cy, r, n, rot=0): return " ".join(f"{cx + r * math.cos(2 * math.pi * k / n + rot):.1f},{cy + r * math.sin(2 * math.pi * k / n + rot):.1f}" for k in range(n))
def backdrop(key):
    t = TINT[key]; n = B.LENS[key]["blades"]
    if key == "gauss50":    # 角のある多角形のボケ
        return f'<polygon points="{poly(34, 36, 24, n, .3)}" fill="{t}" opacity=".30"/><polygon points="{poly(76, 74, 30, n, .3)}" fill="{t}" opacity=".22"/>'
    if key == "triplet50":  # 縁の明るい輪（シャボン玉のボケ）
        return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{t}" fill-opacity=".10" stroke="{t}" stroke-width="2.4" opacity=".6"/>' for x, y, r in ((32, 34, 20), (78, 44, 15), (62, 82, 22)))
    if key == "petzval85":  # まん中を囲んで回るボケ
        o = ""
        for k in range(8):
            a = 2 * math.pi * k / 8; x, y = 56 + 38 * math.cos(a), 56 + 38 * math.sin(a)
            o += f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="7" ry="15" transform="rotate({math.degrees(a):.0f} {x:.1f} {y:.1f})" fill="{t}" opacity=".36"/>'
        return o
    if key == "tele85":     # 大きくやわらかい丸
        return f'<circle cx="56" cy="56" r="46" fill="url(#soft)"/>'
    o = ""                   # レトロフォーカス：光の筋（羽根の数の 2 倍）
    for k in range(n * 2):
        a = math.pi * k / n + .2
        o += f'<line x1="84" y1="30" x2="{84 + 60 * math.cos(a):.1f}" y2="{30 + 60 * math.sin(a):.1f}" stroke="{t}" stroke-width="1.6" opacity=".45"/>'
    return o + f'<circle cx="84" cy="30" r="5" fill="{t}" opacity=".9"/>'
def lens(key):
    L = B.LENS[key]; surf = L["s"]; zs = []; z = 0.0
    for s in surf: zs.append(z); z += s["t"]
    H = max(s["sd"] for s in surf); x0, x1 = -1.0, zs[-1] + 1.0; pad = 10
    k = min((S - 2 * pad) / (x1 - x0), (S - 2 * pad) / (2 * H)); ox = pad + ((S - 2 * pad) - (x1 - x0) * k) / 2 - x0 * k
    X = lambda x: ox + x * k; Y = lambda y: S / 2 - y * k; t = TINT[key]; out = ""
    for i in range(len(surf) - 1):
        a, b = surf[i], surf[i + 1]
        if a["n"] <= 1.0: continue
        h1, h2 = min(a["sd"], abs(a["R"]) * .98 if a["R"] else 1e9), min(b["sd"], abs(b["R"]) * .98 if b["R"] else 1e9); Hh = max(h1, h2); N = 12
        pts = [(zs[i] + B.sag(a["R"], h1 * (2 * j / N - 1)), h1 * (2 * j / N - 1)) for j in range(N + 1)] + [(zs[i] + B.sag(a["R"], h1), Hh), (zs[i + 1] + B.sag(b["R"], h2), Hh)]
        pts += [(zs[i + 1] + B.sag(b["R"], h2 * (1 - 2 * j / N)), h2 * (1 - 2 * j / N)) for j in range(N + 1)] + [(zs[i + 1] + B.sag(b["R"], h2), -Hh), (zs[i] + B.sag(a["R"], h1), -Hh)]
        out += '<polygon points="' + " ".join(f"{X(x):.1f},{Y(y):.1f}" for x, y in pts) + f'" fill="{t}" fill-opacity=".42" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>'
    for s, zv in zip(surf, zs):
        if s["stop"]:
            for sg in (1, -1): out += f'<line x1="{X(zv):.1f}" y1="{Y(sg * s["sd"]):.1f}" x2="{X(zv):.1f}" y2="{Y(sg * (H + 1.5)):.1f}" stroke="{t}" stroke-width="3" stroke-linecap="round"/>'
    defs = f'<radialGradient id="soft"><stop offset="0" stop-color="{t}" stop-opacity=".55"/><stop offset="1" stop-color="{t}" stop-opacity="0"/></radialGradient><clipPath id="cp"><rect width="{S}" height="{S}" rx="22"/></clipPath>'
    return wrap(f'<g clip-path="url(#cp)">{backdrop(key)}</g>{out}', defs)

rows = [("レンズ（計算）", [(lens(k), B.NAMES[k]) for k in B.LENS]), ("フィルム", [(can(i), B.FILM[i][0]) for i in range(8)])]
html = '<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#0b0b0d;color:#f2f2f2;font-family:"Noto Sans CJK JP",sans-serif;padding:28px;width:1064px}h1{font-size:26px;margin:0 0 6px}h2{font-size:19px;margin:26px 0 10px;color:#ffd08a}.r{display:flex;gap:14px;align-items:flex-end}.i{width:118px;text-align:center;font-size:13px;line-height:1.3}.i svg{width:112px;height:112px;display:block;margin:0 auto 6px}.sm{margin-top:10px}.sm svg{width:52px;height:52px}.xs svg{width:28px;height:28px}.n{color:#9a9aa2;font-size:13px;margin:8px 0 0}</style><h1>「写り」の見本の図（1 つずつ個性を持たせた案）</h1><p class="n">上から、2 倍・帯の大きさ（52pt）・一覧の大きさ（28pt）</p>'
for title, items in rows:
    html += f"<h2>{title}</h2><div class='r'>" + "".join(f"<div class='i'>{s}{n}</div>" for s, n in items) + "</div>" + "".join(f"<div class='r sm {c}'>" + "".join(f"<div class='i'>{s}</div>" for s, _ in items) + "</div>" for c in ("", "xs"))
(pathlib.Path(__file__).parent / "sheet2.html").write_text(html); print("ok")

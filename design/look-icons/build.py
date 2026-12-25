"""「写り」の帯に並べるレンズとフィルムの絵の見本を SVG で描く。python3 -I build.py
レンズは App/Camera/LensPrescriptions.swift の処方を読み、断面と光の道を実際に計算して描く。
フィルムは App/Camera/Film.swift と同じ数値（地の濃度・ガンマ・粒）を写して描く。"""
import math, re, random, pathlib
ROOT = pathlib.Path(__file__).resolve().parents[2]
src = (ROOT / "App/Camera/LensPrescriptions.swift").read_text()
NAMES = {"gauss50": "ダブルガウス型", "triplet50": "三枚玉", "petzval85": "ペッツバール型", "tele85": "中望遠型", "retro28": "レトロフォーカス型"}
LENS = {}
for m in re.finditer(r"static let (\w+) = LensDesign\(focal: ([\d.]+), maxAperture: ([\d.]+).*?blades: (\d+).*?surfaces: \[(.*?)\n    \]\)", src, re.S):
    surf = [dict(R=float(a), t=float(b), n=float(c), sd=float(d), stop=bool(e)) for a, b, c, d, e in
            re.findall(r"Surface\(radius: (-?[\d.]+), thickness: ([\d.]+), nd: ([\d.]+), vd: [\d.]+, semiDiameter: ([\d.]+)(, isStop: true)?\)", m.group(5))]
    LENS[m.group(1)] = dict(f=float(m.group(2)), fno=float(m.group(3)), blades=int(m.group(4)), s=surf)
assert list(LENS) == list(NAMES), list(LENS)

def sag(R, y):
    if R == 0: return 0.0
    y = min(abs(y), abs(R) * 0.999)
    return R - math.copysign(math.sqrt(R * R - y * y), R)

def trace(surf, y0):
    """軸に平行な光を 1 本通す。けられたら None。返すのは通った点の列。"""
    z = 0.0; zs = []
    for s in surf: zs.append(z); z += s["t"]
    p = (-8.0, y0); d = (1.0, 0.0); n1 = 1.0; pts = [p]
    for s, zv in zip(surf, zs):
        R = s["R"]
        if R == 0:
            t = (zv - p[0]) / d[0]; hit = (zv, p[1] + d[1] * t); nrm = (-1.0, 0.0)
        else:
            c = (zv + R, 0.0); ox, oy = p[0] - c[0], p[1] - c[1]
            b = ox * d[0] + oy * d[1]; disc = b * b - (ox * ox + oy * oy - R * R)
            if disc < 0: return None
            t = -b - math.sqrt(disc) if R > 0 else -b + math.sqrt(disc)
            hit = (p[0] + d[0] * t, p[1] + d[1] * t); nrm = ((hit[0] - c[0]) / abs(R), (hit[1] - c[1]) / abs(R))
            if nrm[0] * d[0] + nrm[1] * d[1] > 0: nrm = (-nrm[0], -nrm[1])
        if abs(hit[1]) > s["sd"]: return None
        n2 = s["n"]; mu = n1 / n2; ci = -(nrm[0] * d[0] + nrm[1] * d[1]); k = 1 - mu * mu * (1 - ci * ci)
        if k < 0: return None
        d = (mu * d[0] + (mu * ci - math.sqrt(k)) * nrm[0], mu * d[1] + (mu * ci - math.sqrt(k)) * nrm[1])
        p = hit; n1 = n2; pts.append(p)
    t = (z - p[0]) / d[0]; pts.append((z, p[1] + d[1] * t))
    return pts

def section(key, S=112, rays=False, fill=False):
    L = LENS[key]; surf = L["s"]; zs = []; z = 0.0
    for s in surf: zs.append(z); z += s["t"]
    total = z; H = max(s["sd"] for s in surf)
    x0, x1 = (-8.0, total) if rays else (-1.0, zs[-1] + 1.0)
    pad = 10; k = min((S - 2 * pad) / (x1 - x0), (S - 2 * pad) / (2 * H))
    ox = pad + ((S - 2 * pad) - (x1 - x0) * k) / 2 - x0 * k
    X = lambda x: ox + x * k; Y = lambda y: S / 2 - y * k
    out = ""
    if rays:
        hs = [surf[[i for i, s in enumerate(surf) if s["stop"]][0]]["sd"] * f for f in (-.8, -.4, 0, .4, .8)]
        first = max(surf[0]["sd"], H)
        cand = [first * i / 40 for i in range(-39, 40)]
        ok = [r for r in (trace(surf, y) for y in cand) if r]
        pick = [ok[round(i * (len(ok) - 1) / 4)] for i in range(5)] if len(ok) >= 5 else ok
        for r in pick:
            out += '<polyline points="' + " ".join(f"{X(x):.1f},{Y(y):.1f}" for x, y in r) + '" fill="none" stroke="#ffb84d" stroke-width="1.5" stroke-linejoin="round" opacity=".95"/>'
    for i in range(len(surf) - 1):
        a, b = surf[i], surf[i + 1]
        if a["n"] <= 1.0: continue
        h1, h2 = min(a["sd"], abs(a["R"]) * .98 if a["R"] else 1e9), min(b["sd"], abs(b["R"]) * .98 if b["R"] else 1e9)
        Hh = max(h1, h2); N = 14
        pts = [(zs[i] + sag(a["R"], h1 * (2 * j / N - 1)), h1 * (2 * j / N - 1)) for j in range(N + 1)]
        pts += [(zs[i] + sag(a["R"], h1), Hh), (zs[i + 1] + sag(b["R"], h2), Hh)]
        pts += [(zs[i + 1] + sag(b["R"], h2 * (1 - 2 * j / N)), h2 * (1 - 2 * j / N)) for j in range(N + 1)]
        pts += [(zs[i + 1] + sag(b["R"], h2), -Hh), (zs[i] + sag(a["R"], h1), -Hh)]
        dth = " ".join(f"{X(x):.1f},{Y(y):.1f}" for x, y in pts)
        out += f'<polygon points="{dth}" fill="{"#6fd8ff" if fill else "none"}" fill-opacity=".28" stroke="{"#c9f2ff" if fill else "#ffffff"}" stroke-width="1.6" stroke-linejoin="round"/>'
    for s, zv in zip(surf, zs):
        if s["stop"]:
            for sg in (1, -1):
                out += f'<line x1="{X(zv):.1f}" y1="{Y(sg * s["sd"]):.1f}" x2="{X(zv):.1f}" y2="{Y(sg * (H + 1.5)):.1f}" stroke="{"#ffffff" if not fill else "#ffe1a6"}" stroke-width="2.2" stroke-linecap="round"/>'
    bg = "#141a24" if fill else "#1b1b1f"
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><rect width="{S}" height="{S}" rx="22" fill="{bg}"/>{out}</svg>'

def front(key, S=112):
    L = LENS[key]; n = L["blades"]; c = S / 2; R = 44; r0 = 20
    P = [(c + r0 * math.cos(2 * math.pi * i / n - .5), c + r0 * math.sin(2 * math.pi * i / n - .5)) for i in range(n)]
    def hit(p, q):
        dx, dy = q[0] - p[0], q[1] - p[1]; l = math.hypot(dx, dy); dx /= l; dy /= l
        ox, oy = p[0] - c, p[1] - c; b = ox * dx + oy * dy
        t = -b + math.sqrt(b * b - (ox * ox + oy * oy - R * R)); return (p[0] + dx * t, p[1] + dy * t)
    Q = [hit(P[i], P[(i + 1) % n]) for i in range(n)]
    o = ""
    for i in range(n):
        g = 46 + 22 * math.sin(2 * math.pi * i / n + 2.2)
        o += f'<path d="M {P[i][0]:.1f} {P[i][1]:.1f} L {Q[i][0]:.1f} {Q[i][1]:.1f} A {R} {R} 0 0 0 {Q[i-1][0]:.1f} {Q[i-1][1]:.1f} Z" fill="rgb({g:.0f},{g:.0f},{g + 8:.0f})" stroke="#0c0c10" stroke-width="1"/>'
    hole = " ".join(f"{x:.1f},{y:.1f}" for x, y in P)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><defs><radialGradient id="g{key}" cx="40%" cy="36%" r="80%"><stop offset="0" stop-color="#fff3d6"/><stop offset="1" stop-color="#ff9a5a"/></radialGradient></defs>'
            f'<rect width="{S}" height="{S}" rx="22" fill="#1b1b1f"/><circle cx="{c}" cy="{c}" r="{R + 4}" fill="#e9e6e2"/><circle cx="{c}" cy="{c}" r="{R}" fill="#0c0c10"/>{o}<polygon points="{hole}" fill="url(#g{key})"/></svg>')

# ---- フィルム（Film.swift と同じ数値） ----
FILM = [  # 名前, 種類, 地の濃度, ガンマ, 彩度, 色の釣り合い, 粒の強さ, 粒の大きさ（1/…）
    ("自然ネガ", "neg", (.22, .58, .88), (.60, .62, .64), 1.00, (1, 1, 1), .025, 3000),
    ("暖色ネガ", "neg", (.24, .62, .92), (.66, .64, .60), 1.12, (1.06, 1, .88), .030, 2600),
    ("高感度ネガ", "neg", (.30, .66, .95), (.55, .56, .57), .90, (1, 1, 1), .060, 1700),
    ("映画ネガ", "neg", (.20, .55, .85), (.58, .60, .60), .92, (1, 1, 1.03), .035, 2800),
    ("鮮やかポジ", "pos", (.15, .15, .15), (1.75, 1.80, 1.85), 1.15, (1, .99, 1.02), .015, 4000),
    ("自然ポジ", "pos", (.15, .15, .15), (1.55, 1.55, 1.55), 1.00, (1.02, 1, .98), .018, 3600),
    ("白黒", "mono", (.25, .25, .25), (.65, .65, .65), 0, (1, 1, 1), .050, 2200),
    ("硬調白黒", "mono", (.22, .22, .22), (.90, .90, .90), 0, (1, 1, 1), .070, 1700),
]
hexc = lambda c: "#%02x%02x%02x" % tuple(max(0, min(255, round(v * 255))) for v in c)
def tone(rgb, f):
    _, kind, _, gam, sat, bal, _, _ = f
    con = {"neg": 1.0, "pos": 1.25, "mono": 1.0 + (gam[0] - .65) * 1.6}[kind]
    y = .27 * rgb[0] + .60 * rgb[1] + .13 * rgb[2]
    out = [(y + (v - y) * sat) * b for v, b in zip(rgb, bal)]
    return [min(1, max(0, .5 + (v - .5) * con)) for v in out]
def base(f):
    if f[1] == "neg": return [10 ** -(d * .75) * 1.15 for d in f[2]]   # 地の濃度から出したオレンジの地（見やすいよう少し明るく）
    return [.07, .07, .08] if f[1] == "pos" else [.30, .30, .31]
def grain(f, x, y, w, h, seed):
    rnd = random.Random(seed); n = int(f[6] * 2600); r = 3000 / f[7] * .55
    return "".join(f'<circle cx="{x + rnd.random() * w:.1f}" cy="{y + rnd.random() * h:.1f}" r="{r:.2f}" fill="{"#fff" if rnd.random() < .5 else "#000"}" opacity=".30"/>' for _ in range(n))
def scene(f, x, y, w, h, i):
    sky, sun, hill, land = (tone(c, f) for c in ((.36, .62, .92), (1, .86, .52), (.20, .50, .30), (.86, .52, .34)))
    cid = f"c{i}{int(x)}"
    return (f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="5"/></clipPath><g clip-path="url(#{cid})">'
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{hexc(sky)}"/><circle cx="{x + w * .70}" cy="{y + h * .36}" r="{h * .17}" fill="{hexc(sun)}"/>'
            f'<path d="M {x} {y + h * .78} Q {x + w * .3} {y + h * .40} {x + w * .62} {y + h * .74} T {x + w} {y + h * .62} V {y + h} H {x} Z" fill="{hexc(hill)}"/>'
            f'<path d="M {x} {y + h * .9} Q {x + w * .5} {y + h * .70} {x + w} {y + h * .88} V {y + h} H {x} Z" fill="{hexc(land)}"/>{grain(f, x, y, w, h, i)}</g>')
def frame(i, S=112):
    f = FILM[i]; b = hexc(base(f)); hole = "#0e0e10"
    holes = "".join(f'<rect x="{x}" y="{y}" width="13" height="10" rx="2.5" fill="{hole}"/>' for y in (9, 93) for x in (10, 37, 62, 89))
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><rect width="{S}" height="{S}" rx="22" fill="{b}"/>{holes}{scene(f, 12, 27, 88, 58, i)}</svg>'
def curve(i, S=112):
    f = FILM[i]; o = ""
    cols = ["#ff5a52", "#4cd964", "#4aa3ff"] if f[1] != "mono" else ["#f2f2f2"]
    for ch, col in enumerate(cols):
        g = f[3][ch]; dmin = f[2][ch]; rng = 2.3 if f[1] != "pos" else 3.1
        pts = []
        for j in range(41):
            le = -2.2 + 4.4 * j / 40                      # log 露光
            dns = dmin + rng / (1 + math.exp(-4 * g * le / rng * 1.0))  # 肩と足のある S 字（直線部の傾きがガンマ）
            if f[1] == "pos": dns = dmin + rng - (dns - dmin)
            pts.append((14 + 84 * j / 40, 98 - 84 * dns / 3.6))
        o += '<polyline points="' + " ".join(f"{x:.1f},{y:.1f}" for x, y in pts) + f'" fill="none" stroke="{col}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><rect width="{S}" height="{S}" rx="22" fill="#17171b"/>'
            f'<path d="M 14 12 V 98 H 100" fill="none" stroke="#6c6c74" stroke-width="1.5"/>{o}</svg>')
def can(i, S=112):
    f = FILM[i]; band = hexc(tone((.36, .62, .92), f) if f[1] != "mono" else (.82, .82, .82)); acc = hexc(tone((.95, .60, .25), f) if f[1] != "mono" else (.2, .2, .2))
    b = hexc(base(f))
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}"><defs><linearGradient id="m{i}" x1="0" x2="1"><stop offset="0" stop-color="#8d8d93"/><stop offset=".35" stop-color="#f1f1f3"/><stop offset="1" stop-color="#6d6d73"/></linearGradient>'
            f'<linearGradient id="s{i}" x1="0" x2="1"><stop offset="0" stop-color="#000" stop-opacity=".35"/><stop offset=".35" stop-color="#fff" stop-opacity=".18"/><stop offset="1" stop-color="#000" stop-opacity=".4"/></linearGradient></defs>'
            f'<rect width="{S}" height="{S}" rx="22" fill="#1b1b1f"/><rect x="62" y="40" width="40" height="46" fill="{b}"/>'
            + "".join(f'<rect x="{x}" y="{y}" width="7" height="5" rx="1" fill="#1b1b1f"/>' for y in (44, 77) for x in (70, 82, 94)) +
            f'<rect x="40" y="10" width="14" height="10" rx="2" fill="url(#m{i})"/><rect x="22" y="18" width="50" height="8" rx="3" fill="url(#m{i})"/>'
            f'<rect x="24" y="26" width="46" height="68" fill="{band}"/><rect x="24" y="52" width="46" height="16" fill="{acc}"/><rect x="24" y="26" width="46" height="68" fill="url(#s{i})"/>'
            f'<rect x="22" y="92" width="50" height="8" rx="3" fill="url(#m{i})"/></svg>')

out = pathlib.Path(__file__).parent
rows = [("レンズ 1：断面の線", [(section(k), NAMES[k]) for k in LENS]),
        ("レンズ 2：断面と光の道（処方から計算）", [(section(k, rays=True, fill=True), NAMES[k]) for k in LENS]),
        ("レンズ 3：正面と絞りの羽根（枚数は処方どおり）", [(front(k), NAMES[k]) for k in LENS]),
        ("フィルム 1：コマ（地の色と写りの色）", [(frame(i), FILM[i][0]) for i in range(8)]),
        ("フィルム 2：特性曲線", [(curve(i), FILM[i][0]) for i in range(8)]),
        ("フィルム 3：パトローネ", [(can(i), FILM[i][0]) for i in range(8)])]
html = '<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#0b0b0d;color:#f2f2f2;font-family:"Noto Sans CJK JP",sans-serif;padding:28px;width:1064px}h1{font-size:26px;margin:0 0 6px}h2{font-size:19px;margin:26px 0 10px;color:#ffd08a}.r{display:flex;gap:14px;align-items:flex-end}.i{width:118px;text-align:center;font-size:13px;line-height:1.3}.i svg{width:112px;height:112px;display:block;margin:0 auto 6px}.sm{margin-top:10px}.sm svg{width:56px;height:56px}.sm .i{width:118px}.n{color:#9a9aa2;font-size:13px;margin:8px 0 0}</style><h1>「写り」の帯に並べる絵の見本</h1><p class="n">上が 2 倍の大きさ、下が帯に出る実際の大きさ（56pt）</p>'
for n, (title, items) in enumerate(rows):
    html += f"<h2>{title}</h2><div class='r'>" + "".join(f"<div class='i'>{s}{name}</div>" for s, name in items) + "</div><div class='r sm'>" + "".join(f"<div class='i'>{s}</div>" for s, _ in items) + "</div>"
    for j, (s, name) in enumerate(items): (out / f"svg-{n + 1}-{j + 1}.svg").write_text(s)
(out / "sheet.html").write_text(html); print("ok", {k: len(v["s"]) for k, v in LENS.items()})

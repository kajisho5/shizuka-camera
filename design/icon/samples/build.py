"""アイコンの見本 4 案を SVG で描く（文字なし・1024 の正方形）。python3 build.py"""
import math
S = 1024; C = S / 2

def svg(body, defs=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}"><defs>{defs}</defs>{body}</svg>'

# ---- A：コーティングのあるガラス ----
def a():
    d = '''
<radialGradient id="bg" cx="50%" cy="38%" r="75%"><stop offset="0" stop-color="#2a2533"/><stop offset="1" stop-color="#07060a"/></radialGradient>
<linearGradient id="metal" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f4f2f0"/><stop offset=".45" stop-color="#b9b4b0"/><stop offset="1" stop-color="#6e6a68"/></linearGradient>
<linearGradient id="metal2" x1="1" y1="1" x2="0" y2="0"><stop offset="0" stop-color="#e9e6e3"/><stop offset="1" stop-color="#55514f"/></linearGradient>
<radialGradient id="glass" cx="42%" cy="38%" r="70%"><stop offset="0" stop-color="#3b2a66"/><stop offset=".45" stop-color="#1a1238"/><stop offset=".8" stop-color="#0a0818"/><stop offset="1" stop-color="#020204"/></radialGradient>
<radialGradient id="deep" cx="50%" cy="50%" r="50%"><stop offset="0" stop-color="#000"/><stop offset=".7" stop-color="#0b0a1c"/><stop offset="1" stop-color="#2a1d52"/></radialGradient>
<filter id="b20" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="20"/></filter>
<filter id="b8" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="8"/></filter>
<clipPath id="gc"><circle cx="512" cy="512" r="262"/></clipPath>'''
    b = f'''<rect width="{S}" height="{S}" fill="url(#bg)"/>
<circle cx="512" cy="530" r="408" fill="#000" opacity=".55" filter="url(#b20)"/>
<circle cx="512" cy="512" r="400" fill="url(#metal)"/>
<circle cx="512" cy="512" r="384" fill="none" stroke="#3a3735" stroke-width="26" stroke-dasharray="7 9" opacity=".55"/>
<circle cx="512" cy="512" r="356" fill="url(#metal2)"/>
<circle cx="512" cy="512" r="340" fill="#121114"/>
<circle cx="512" cy="512" r="300" fill="none" stroke="#b0447a" stroke-width="5"/>
<circle cx="512" cy="512" r="282" fill="#050507"/>
<circle cx="512" cy="512" r="262" fill="url(#glass)"/>
<g clip-path="url(#gc)">
<circle cx="512" cy="512" r="120" fill="url(#deep)"/>
<ellipse cx="610" cy="640" rx="120" ry="84" fill="#19c7b2" opacity=".42" filter="url(#b20)"/>
<ellipse cx="660" cy="560" rx="70" ry="52" fill="#c94fd6" opacity=".45" filter="url(#b20)"/>
<ellipse cx="400" cy="390" rx="130" ry="70" fill="#ffd9a8" opacity=".30" filter="url(#b20)" transform="rotate(-38 400 390)"/>
<path d="M 318 470 A 200 200 0 0 1 470 318" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" opacity=".85" filter="url(#b8)"/>
<path d="M 318 470 A 200 200 0 0 1 470 318" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round"/>
<circle cx="612" cy="618" r="13" fill="#fff" opacity=".8"/>
</g>'''
    return svg(b, d)

# ---- B：ネガのフィルム ----
def b():
    d = '''
<linearGradient id="base" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f6efe4"/><stop offset="1" stop-color="#e6d9c6"/></linearGradient>
<linearGradient id="neg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d9741f"/><stop offset=".5" stop-color="#b9500f"/><stop offset="1" stop-color="#8a3308"/></linearGradient>
<radialGradient id="img" cx="45%" cy="40%" r="75%"><stop offset="0" stop-color="#3fd0e0"/><stop offset=".5" stop-color="#156a86"/><stop offset="1" stop-color="#0a2a40"/></radialGradient>
<filter id="sh" x="-20%" y="-20%" width="140%" height="160%"><feGaussianBlur stdDeviation="22"/></filter>
<filter id="b10" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="10"/></filter>
<clipPath id="fr"><rect x="252" y="322" width="520" height="380" rx="26"/></clipPath>'''
    holes = "".join(f'<rect x="{x}" y="{y}" width="58" height="42" rx="11" fill="#f1e8da"/>' for y in (240, 742) for x in range(-18, 1040, 104))
    body = f'''<rect width="{S}" height="{S}" fill="url(#base)"/>
<g transform="rotate(-9 512 512)">
<rect x="-80" y="232" width="1184" height="600" fill="#5a2a08" opacity=".35" filter="url(#sh)"/>
<rect x="-80" y="212" width="1184" height="600" fill="url(#neg)"/>
{holes}
<rect x="-300" y="322" width="520" height="380" rx="26" fill="#6e2a06" opacity=".55"/>
<rect x="804" y="322" width="520" height="380" rx="26" fill="#6e2a06" opacity=".55"/>
<rect x="252" y="322" width="520" height="380" rx="26" fill="url(#img)"/>
<g clip-path="url(#fr)">
<circle cx="512" cy="512" r="150" fill="none" stroke="#e9fbff" stroke-width="16" opacity=".95"/>
<circle cx="512" cy="512" r="104" fill="#062033"/>
<circle cx="512" cy="512" r="104" fill="none" stroke="#7fe3ee" stroke-width="5" opacity=".7"/>
<path d="M 440 500 A 74 74 0 0 1 500 440" fill="none" stroke="#fff" stroke-width="12" stroke-linecap="round"/>
<ellipse cx="560" cy="560" rx="34" ry="24" fill="#ff9a4a" opacity=".55" filter="url(#b10)"/>
</g>
<rect x="-80" y="212" width="1184" height="14" fill="#fff" opacity=".16"/>
</g>'''
    return svg(body, d)

# ---- C：絞りの羽根 ----
def c(n=9, r0=150, R=372, rot=-14):
    P = [(C + r0 * math.cos(math.radians(rot + 360 * i / n)), C + r0 * math.sin(math.radians(rot + 360 * i / n))) for i in range(n)]
    def hit(p, q):  # p→q の先が半径 R の円に当たる点
        dx, dy = q[0] - p[0], q[1] - p[1]; L = math.hypot(dx, dy); dx /= L; dy /= L
        ox, oy = p[0] - C, p[1] - C; bq = ox * dx + oy * dy
        t = -bq + math.sqrt(bq * bq - (ox * ox + oy * oy - R * R))
        return (p[0] + dx * t, p[1] + dy * t)
    Q = [hit(P[i], P[(i + 1) % n]) for i in range(n)]
    cols = ["#7a1f55", "#8c2760", "#9e316b", "#b03d77", "#c04b83", "#b03d77", "#9e316b", "#8c2760", "#6c1a4b"]
    blades = ""
    for i in range(n):
        p, q, qp = P[i], Q[i], Q[i - 1]
        blades += f'<path d="M {p[0]:.1f} {p[1]:.1f} L {q[0]:.1f} {q[1]:.1f} A {R} {R} 0 0 0 {qp[0]:.1f} {qp[1]:.1f} Z" fill="{cols[i % len(cols)]}"/>'
        blades += f'<path d="M {p[0]:.1f} {p[1]:.1f} L {q[0]:.1f} {q[1]:.1f}" stroke="#f3c6dc" stroke-width="5" opacity=".55" stroke-linecap="round"/>'
    hole = " ".join(f"{x:.1f},{y:.1f}" for x, y in P)
    d = '''
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fffdfb"/><stop offset="1" stop-color="#f3ebe6"/></linearGradient>
<radialGradient id="light" cx="42%" cy="38%" r="75%"><stop offset="0" stop-color="#fff6ea"/><stop offset=".55" stop-color="#ffc79a"/><stop offset="1" stop-color="#f08a7a"/></radialGradient>
<radialGradient id="shade" cx="50%" cy="50%" r="50%"><stop offset=".38" stop-color="#000" stop-opacity=".0"/><stop offset=".42" stop-color="#2a0a1e" stop-opacity=".35"/><stop offset=".75" stop-color="#2a0a1e" stop-opacity="0"/></radialGradient>
<filter id="sh" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="26"/></filter>'''
    body = f'''<rect width="{S}" height="{S}" fill="url(#bg)"/>
<circle cx="512" cy="540" r="{R + 30}" fill="#7a1f55" opacity=".28" filter="url(#sh)"/>
<circle cx="512" cy="512" r="{R + 34}" fill="#fff"/>
<circle cx="512" cy="512" r="{R + 34}" fill="none" stroke="#e2d5cf" stroke-width="4"/>
<circle cx="512" cy="512" r="{R + 6}" fill="#4a1034"/>
{blades}
<circle cx="512" cy="512" r="{R}" fill="url(#shade)"/>
<polygon points="{hole}" fill="url(#light)"/>
<polygon points="{hole}" fill="none" stroke="#fff" stroke-width="6" opacity=".7"/>'''
    return svg(body, d)

# ---- D：レンズの断面と光（模式図。光線は追っていない） ----
def elem(x1, x2, R1, R2, h):
    sag = lambda R: R - math.copysign(math.sqrt(R * R - h * h), R)
    a1, a2 = x1 + sag(R1), x2 + sag(R2)
    return (f'M {a1:.1f} {C - h} A {abs(R1)} {abs(R1)} 0 0 {0 if R1 > 0 else 1} {a1:.1f} {C + h} '
            f'L {a2:.1f} {C + h} A {abs(R2)} {abs(R2)} 0 0 {1 if R2 > 0 else 0} {a2:.1f} {C - h} Z')
def dd():
    front = [(150, 232, 330, 1100, 250), (262, 372, 215, 165, 150)]
    els = front + [(S - x2, S - x1, -R2, -R1, h) for x1, x2, R1, R2, h in front]
    glass = "".join(f'<path d="{elem(*e)}" fill="url(#gl)" stroke="#bff3ff" stroke-width="6" stroke-linejoin="round"/>' for e in els)
    rays = ""
    for dy, col in ((-190, "#ffb347"), (-95, "#ffc56b"), (0, "#ffe2a8"), (95, "#ffc56b"), (190, "#ffb347")):
        pts = [(0, C + dy), (190, C + dy), (320, C + dy * .62), (512, C + dy * .40), (704, C + dy * .46), (834, C + dy * .58), (972, C)]
        rays += '<polyline points="' + " ".join(f"{x:.0f},{y:.0f}" for x, y in pts) + f'" fill="none" stroke="{col}" stroke-width="9" stroke-linejoin="round" stroke-linecap="round"/>'
    d = '''
<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#101a2c"/><stop offset="1" stop-color="#05080f"/></linearGradient>
<linearGradient id="gl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7fe6ff" stop-opacity=".50"/><stop offset=".5" stop-color="#3aa9d8" stop-opacity=".22"/><stop offset="1" stop-color="#7fe6ff" stop-opacity=".50"/></linearGradient>
<pattern id="grid" width="64" height="64" patternUnits="userSpaceOnUse"><path d="M 64 0 H 0 V 64" fill="none" stroke="#6fb7ff" stroke-width="1.5" opacity=".13"/></pattern>
<filter id="glow" x="-20%" y="-50%" width="140%" height="200%"><feGaussianBlur stdDeviation="12"/></filter>
<filter id="g2" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="22"/></filter>'''
    body = f'''<rect width="{S}" height="{S}" fill="url(#bg)"/><rect width="{S}" height="{S}" fill="url(#grid)"/>
<line x1="0" y1="512" x2="{S}" y2="512" stroke="#8fd0ff" stroke-width="3" stroke-dasharray="26 12 6 12" opacity=".45"/>
<g opacity=".7" filter="url(#glow)">{rays}</g>{rays}
{glass}
<rect x="500" y="250" width="24" height="158" rx="6" fill="#e8f6ff"/><rect x="500" y="616" width="24" height="158" rx="6" fill="#e8f6ff"/>
<circle cx="972" cy="512" r="46" fill="#ffd27a" opacity=".8" filter="url(#g2)"/><circle cx="972" cy="512" r="15" fill="#fff"/>'''
    return svg(body, d)

for k, f in (("A", a), ("B", b), ("C", c), ("D", dd)):
    open(f"icon-{k}.svg", "w").write(f())
print("ok")

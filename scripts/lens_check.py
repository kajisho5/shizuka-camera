#!/usr/bin/env python3
"""レンズ（計算）F71 の処方の確かめ（と設計の手伝い）。

App/Camera/LensPrescriptions.swift と同じ処方を持ち、光線を順に追って次を確かめる：
- 焦点距離（近軸）・F 値（近軸の入射瞳から）・像面までの距離（軸上の緑のスポットが最小になる所）
- 無限遠で、軸上・画面の 0.7・四隅の像の高さでの、緑のスポットの RMS 半径（像が結ぶか）
- 四隅で、開放の光のうち通る割合（口径食。光が全部けられていないか）
- 歪曲（四隅での、実光線の像の高さ ÷ f·tanθ − 1）と、色ごとの焦点のずれ

使い方：
  python3 scripts/lens_check.py                 # 確かめる（表を出す）
  python3 scripts/lens_check.py --swift-file > App/Camera/LensPrescriptions.swift   # アプリの処方の表を作る
  python3 scripts/lens_check.py --optimize NAME # その処方の曲率と間隔を動かして整える（設計の手伝い。結果は手で LENSES に写す）

処方はどれも、その「型」（ダブルガウス・三枚玉・ペッツバール・中望遠・レトロフォーカス）の一般的な形に似せて
自前で整えた近似で、実在の製品の処方ではない。ガラスは屈折率 nd とアッベ数 vd だけで表す
（C・d・F 線の分散を 1/λ² の 1 次で近似。アプリも同じ式）。
有効半径（レンズの縁）は処方に書かず、ここで「開放の軸上の光が全部通り、画面の 0.6 の光も全部通る」大きさに決める
（広角だけは 0.75。処方の sd_field）
（四隅では縁で光が欠けて、ボケがレモン形になる。実際のレンズの決め方に似せた近似）。
"""
import math
import sys

import numpy as np

# 波長（µm）：赤 C 線・緑 d 線・青 F 線
WAVES = {"R": 0.65627, "G": 0.58756, "B": 0.48613}


def index(nd, vd, wl):
    """nd・vd から波長 wl の屈折率（1/λ² の 1 次の近似）。空気は 1"""
    if nd == 1.0:
        return 1.0
    dn = (nd - 1.0) / vd  # nF − nC
    k = (1 / wl**2 - 1 / WAVES["G"]**2) / (1 / WAVES["B"]**2 - 1 / WAVES["R"]**2)
    return nd + dn * k


# 処方：面ごとに（曲率半径 R［mm。0 は平面、"STOP" は絞り］, 次の面までの厚さ・間隔［mm］, 面のうしろの媒質の nd, vd）。
# 最後の間隔（像面まで）はここで決め直す。
LENSES = {
    # ダブルガウス型 50mm F2：凸の単レンズ・凸凹の貼り合わせ、絞り、凹凸の貼り合わせ・凸の単レンズ（＋後ろにもう 1 枚）
    # F1.4 も試したが、このガラスと枚数では F1.8 より明るくすると縁の厚さが負になった（形が成り立たない）ので F2 にした
    "gauss50": dict(
        name="ダブルガウス型 50mm F2", f=50.0, fno=2.0, half_field=23.4, stops=[2, 2.8, 4, 5.6, 8, 11, 16], blades=8,
        surfaces=[
            (32.864, 4.176, 1.6074, 56.7),
            (121.647, 0.565, 1.0, 0),
            (20.422, 6.776, 1.6229, 60.3),
            (0.000, 2.387, 1.6034, 38.0),
            (13.415, 6.273, 1.0, 0),
            ("STOP", 6.904, 1.0, 0),
            (-15.087, 2.485, 1.6034, 38.0),
            (0.000, 5.453, 1.6229, 60.3),
            (-19.944, 0.303, 1.0, 0),
            (82.631, 3.108, 1.6229, 60.3),
            (-48.116, 28.000, 1.0, 0),
        ]),
    # 三枚玉（トリプレット）50mm F2.8：凸・凹・凸。絞りは凹の後ろ
    "triplet50": dict(
        name="三枚玉 50mm F2.8", f=50.0, fno=2.8, half_field=23.4, stops=[2.8, 4, 5.6, 8, 11, 16], blades=6,
        surfaces=[
            (18.135, 5.123, 1.6204, 60.3),
            (354.922, 1.272, 1.0, 0),
            (-78.541, 3.283, 1.62, 36.4),
            (16.492, 2.195, 1.0, 0),
            ("STOP", 4.287, 1.0, 0),
            (43.554, 7.351, 1.6204, 60.3),
            (-39.763, 41.000, 1.0, 0),
        ]),
    # ペッツバール型 85mm F2：前の貼り合わせ・広い間隔・後ろの空気を挟んだ 2 枚。像面の湾曲が強く、四隅のボケが回る
    "petzval85": dict(
        name="ペッツバール型 85mm F2", f=85.0, fno=2.0, half_field=14.3, stops=[2, 2.8, 4, 5.6, 8, 11], blades=10,
        # 中央はよく写り、周りが流れるのがこの型の性格なので、整えるときは中央のスポットを重く見る
        center_weight=4.0,
        surfaces=[
            ("STOP", 28.051, 1.0, 0),
            (115.535, 12.210, 1.6204, 60.3),
            (-51.676, 7.779, 1.62, 36.4),
            (0.000, 37.922, 1.0, 0),
            (58.122, 8.965, 1.62, 36.4),
            (40.053, 12.535, 1.0, 0),
            (53.106, 23.257, 1.6204, 60.3),
            (-190.966, 30.000, 1.0, 0),
        ]),
    # 中望遠型 85mm F1.8：ガウス型を元に前の群を強くした 6 枚
    "tele85": dict(
        name="中望遠型 85mm F1.8", f=85.0, fno=1.8, half_field=14.3, stops=[1.8, 2.8, 4, 5.6, 8, 11, 16], blades=9,
        surfaces=[
            (49.615, 7.758, 1.6074, 56.7),
            (158.696, 0.929, 1.0, 0),
            (32.080, 12.080, 1.6229, 60.3),
            (0.000, 3.583, 1.6034, 38.0),
            (19.778, 12.366, 1.0, 0),
            ("STOP", 11.127, 1.0, 0),
            (-22.900, 3.568, 1.6034, 38.0),
            (0.000, 9.467, 1.6229, 60.3),
            (-32.673, 0.650, 1.0, 0),
            (155.974, 5.848, 1.6229, 60.3),
            (-59.891, 48.000, 1.0, 0),
        ]),
    # レトロフォーカス型 28mm F2.8：前に大きな凹のメニスカス、間隔、凸の群、絞り、後ろの群。像面までが焦点距離より長い
    "retro28": dict(
        name="レトロフォーカス型 28mm F2.8", f=28.0, fno=2.8, half_field=37.7, stops=[2.8, 4, 5.6, 8, 11, 16], blades=7,
        # 広角は四隅の光が強く欠ける。縁を画面の 0.75 の光まで通す大きさにして、四隅の光を開放で半分ほど残す
        sd_field=0.75,
        surfaces=[
            (74.073, 2.000, 1.6204, 60.3),
            (16.546, 12.015, 1.0, 0),
            (27.944, 6.496, 1.755, 52.3),
            (-109.713, 8.994, 1.0, 0),
            ("STOP", 1.998, 1.0, 0),
            (-28.699, 1.200, 1.728, 28.5),
            (23.816, 1.512, 1.0, 0),
            (46.077, 4.827, 1.788, 47.4),
            (-25.107, 0.200, 1.0, 0),
            (219.213, 3.798, 1.755, 52.3),
            (-51.468, 38.000, 1.0, 0),
        ]),
}

BIG = 1.0e4


class System:
    def __init__(self, spec):
        self.spec = spec
        self.surf = []
        for R, t, nd, vd in spec["surfaces"]:
            stop = R == "STOP"
            c = 0.0 if stop or R == 0 else 1.0 / R
            self.surf.append(dict(c=c, t=t, nd=nd, vd=vd, sd=BIG, stop=stop))
        self.stop_index = next(i for i, s in enumerate(self.surf) if s["stop"])

    def n_after(self, i, wl):
        s = self.surf[i]
        return index(s["nd"], s["vd"], wl)

    def paraxial(self, y, nu, wl=WAVES["G"], end=None):
        """近軸（y, n·u）を第 1 面から end の面まで（end の面での屈折のあと、移らない）"""
        end = len(self.surf) if end is None else end
        n = 1.0
        for i in range(end):
            s = self.surf[i]
            n2 = self.n_after(i, wl)
            nu = nu - y * (n2 - n) * s["c"]
            n = n2
            if i < end - 1:
                y = y + s["t"] * nu / n
        return y, nu

    def efl(self, wl=WAVES["G"]):
        return -1.0 / self.paraxial(1.0, 0.0, wl)[1]

    def bfd(self, wl=WAVES["G"]):
        y, nu = self.paraxial(1.0, 0.0, wl)
        return -y / nu

    def stop_map(self):
        """第 1 面の頂点の平面の光線 (y, u) → 絞りでの高さ：A·y + B·u"""
        k = self.stop_index
        if k == 0:
            return 1.0, 0.0

        def to_stop(y, u):
            n = 1.0
            nu = u
            for i in range(k):
                s = self.surf[i]
                n2 = self.n_after(i, WAVES["G"])
                nu = nu - y * (n2 - n) * s["c"]
                n = n2
                y = y + s["t"] * nu / n
            return y
        return to_stop(1.0, 0.0), to_stop(0.0, 1.0)

    def entrance_pupil(self):
        """入射瞳の位置（第 1 面の頂点から像の側が正）と半径"""
        A, B = self.stop_map()
        return B / A, self.stop_radius / A

    def set_fno(self, fno):
        A, _ = self.stop_map()
        self.stop_radius = self.efl() / (2 * fno) * A

    def trace(self, P, D, wl, blades=0, record=False):
        P = P.copy(); D = D.copy()
        alive = np.ones(len(P), dtype=bool)
        heights = []
        z0 = 0.0
        n = 1.0
        for i, s in enumerate(self.surf):
            c = s["c"]
            if c == 0:
                tt = (z0 - P[:, 2]) / D[:, 2]
            else:
                Rr = 1.0 / c
                C = np.array([0, 0, z0 + Rr])
                L = P - C
                b = np.sum(L * D, axis=1)
                cc = np.sum(L * L, axis=1) - Rr * Rr
                disc = b * b - cc
                alive &= disc >= 0
                sq = np.sqrt(np.maximum(disc, 0))
                tt = np.where(Rr > 0, -b - sq, -b + sq)
            X = P + D * tt[:, None]
            h = np.hypot(X[:, 0], X[:, 1])
            if s["stop"]:
                if blades >= 3:
                    ang = np.arctan2(X[:, 1], X[:, 0])
                    seg = 2 * math.pi / blades
                    a = np.mod(ang, seg) - seg / 2
                    alive &= h <= self.stop_radius * math.cos(seg / 2) / np.cos(a)
                else:
                    alive &= h <= self.stop_radius
            else:
                alive &= h <= s["sd"]
            if record:
                heights.append(h.copy())
            n2 = self.n_after(i, wl)
            if n2 != n:
                if c == 0:
                    Nn = np.tile(np.array([0, 0, 1.0]), (len(P), 1))
                else:
                    Nn = (X - np.array([0, 0, z0 + 1.0 / c])) * c
                    Nn = Nn * np.sign(Nn[:, 2:3] + 1e-30)
                cosi = np.sum(D * Nn, axis=1)
                mu = n / n2
                k = 1 - mu * mu * (1 - cosi * cosi)
                alive &= k >= 0
                D = mu * D + (np.sqrt(np.maximum(k, 0)) - mu * cosi)[:, None] * Nn
                D /= np.linalg.norm(D, axis=1)[:, None]
            n = n2
            P = X
            z0 += s["t"]
        tt = (z0 - P[:, 2]) / D[:, 2]
        Q = P + D * tt[:, None]
        if record:
            return Q, alive, heights
        return Q, alive


def pupil_grid(n):
    u = (np.arange(n) + 0.5) / n * 2 - 1
    X, Y = np.meshgrid(u, u)
    m = X * X + Y * Y <= 1.0
    return X[m], Y[m]


def rays_inf(sysm, theta_deg, n=40, over=1.3):
    """無限遠の物（y の向きに角度 θ）からの光線を、入射瞳より少し広い格子に向ける"""
    zep, rep = sysm.entrance_pupil()
    t = math.radians(theta_deg)
    px, py = pupil_grid(n)
    px = px * rep * over; py = py * rep * over
    D = np.tile(np.array([0, math.sin(t), math.cos(t)]), (len(px), 1))
    E = np.stack([px, py, np.full_like(px, zep)], axis=1)
    return E - D * (zep + 50.0), D


def spot(sysm, theta, wl, n=40):
    P, D = rays_inf(sysm, theta, n)
    Q, alive = sysm.trace(P, D, wl)
    return Q[alive], alive


def rms(q):
    if len(q) < 3:
        return float("nan")
    c = q[:, :2].mean(axis=0)
    return float(np.sqrt(np.mean(np.sum((q[:, :2] - c) ** 2, axis=1))))


def auto_sd(sysm):
    """有効半径：開放の軸上の光と、画面の 0.6 の光が全部通る大きさ（絞りの外の面）"""
    for s in sysm.surf:
        if not s["stop"]:
            s["sd"] = BIG
    hf = sysm.spec["half_field"]
    need = np.zeros(len(sysm.surf))
    for frac in (0.0, sysm.spec.get("sd_field", 0.6)):
        P, D = rays_inf(sysm, hf * frac, n=48, over=1.0)
        Q, alive, hs = sysm.trace(P, D, WAVES["G"], record=True)
        for i, h in enumerate(hs):
            if alive.any():
                need[i] = max(need[i], h[alive].max())
    for i, s in enumerate(sysm.surf):
        if not s["stop"]:
            s["sd"] = need[i] * 1.01 + 0.05


def sag(c, h):
    if c == 0:
        return 0.0
    R = 1.0 / c
    if h >= abs(R):
        return float("inf") * np.sign(R)
    return R - math.copysign(math.sqrt(R * R - h * h), R)


def edge_thickness(sysm, heights=None):
    """面と次の面の、縁（有効半径の大きいほう）での間の厚さ。いちばん薄い所（mm）。heights を渡せばその高さで"""
    worst = float("inf")
    for i in range(len(sysm.surf) - 1):
        a, b = sysm.surf[i], sysm.surf[i + 1]
        if heights is not None:
            h = max(heights[i], heights[i + 1])
        else:
            ha = sysm.stop_radius if a["stop"] else a["sd"]
            hb = sysm.stop_radius if b["stop"] else b["sd"]
            h = max(ha, hb)
        e = a["t"] - sag(a["c"], h) + sag(b["c"], h)
        worst = min(worst, e)
    return worst


def ray_heights(sysm, hf):
    """開放の軸上の光と、画面の 0.6 の光の、面ごとのいちばん高い所"""
    need = np.zeros(len(sysm.surf))
    for frac in (0.0, sysm.spec.get("sd_field", 0.6)):
        P, D = rays_inf(sysm, hf * frac, n=12, over=1.0)
        Q, alive, hs = sysm.trace(P, D, WAVES["G"], record=True)
        for i, h in enumerate(hs):
            if alive.any():
                need[i] = max(need[i], h[alive].max())
    return need


def best_focus(sysm):
    """軸上の緑の RMS が最小になるように、像面までの距離を近軸の値の前後で選ぶ"""
    base = sysm.bfd()
    best = (1e9, base)
    for d in np.linspace(-0.4, 0.4, 41):
        sysm.surf[-1]["t"] = base + d
        r = rms(spot(sysm, 0.0, WAVES["G"])[0])
        if r < best[0]:
            best = (r, base + d)
    sysm.surf[-1]["t"] = best[1]


def build(spec):
    s = System(spec)
    s.surf[-1]["t"] = s.bfd()
    s.set_fno(spec["fno"])
    best_focus(s)
    auto_sd(s)
    return s


def report(key, spec):
    s = build(spec)
    f = s.efl()
    zep, rep = s.entrance_pupil()
    fno = f / (2 * rep)
    out = [f"{key}: {spec['name']}",
           f"  焦点距離 {f:.2f} mm（目標 {spec['f']}）  F {fno:.2f}（目標 {spec['fno']}）  像面まで {s.surf[-1]['t']:.2f} mm  絞りの半径 {s.stop_radius:.2f} mm"]
    hf = spec["half_field"]
    open_count = len(pupil_grid(40)[0])
    for frac in (0.0, 0.7, 1.0):
        th = hf * frac
        q, alive = spot(s, th, WAVES["G"])
        # 通る光：入射瞳の円（over=1.3 の格子のうち 1/1.3² が瞳の中）に対する割合
        passed = alive.sum() / (open_count / 1.3**2)
        out.append(f"  像の高さ {frac:.1f}（{th:.1f}°）: 緑の RMS {rms(q) * 1000:.1f} µm  通る光（開放の軸上を 100%）{passed * 100:.0f}%")
    t = math.radians(hf)
    D = np.array([[0, math.sin(t), math.cos(t)]])
    P = np.array([[0, 0, zep]]) - D * (zep + 50)
    Q, ok = s.trace(P, D, WAVES["G"])
    dist = abs(Q[0, 1]) / (f * math.tan(t)) - 1
    out.append(f"  四隅の歪曲 {dist * 100:+.2f}%")
    out.append(f"  縁のいちばん薄い所 {edge_thickness(s):.2f} mm（負なら形が成り立たない）")
    out.append(f"  色ごとの焦点のずれ（近軸、緑から）: 赤 {(s.bfd(WAVES['R']) - s.bfd()) * 1000:+.0f} µm  青 {(s.bfd(WAVES['B']) - s.bfd()) * 1000:+.0f} µm")
    return "\n".join(out), s


def optimize(key, rounds=400, fno=None):
    """曲率・厚さ・間隔・像面の位置を動かして、焦点距離を合わせ、3 色・4 つの像の高さのスポットを小さくする。
    明るいレンズは、暗い F 値から順に開けていく（途中の F 値で整えてから次へ）"""
    from scipy.optimize import least_squares
    spec = dict(LENSES[key])
    if fno:
        spec["fno"] = fno
    base = [list(x) for x in spec["surfaces"]]
    var = [(i, 0) for i, x in enumerate(base) if x[0] != "STOP"] + [(i, 1) for i in range(len(base) - 1)]
    x = np.array([(1.0 / base[i][0] if base[i][0] != 0 else 0.0) if j == 0 else base[i][1] for i, j in var] + [0.0])
    lo = [(-0.2 if j == 0 else (1.0 if base[i][2] != 1.0 else 0.15)) for i, j in var] + [-3.0]
    hi = [(0.2 if j == 0 else 40.0) for i, j in var] + [3.0]
    x = np.clip(x, np.array(lo) + 1e-9, np.array(hi) - 1e-9)

    def make(x):
        surfs = [list(s) for s in base]
        for (i, j), v in zip(var, x[:-1]):
            if j == 0:
                surfs[i][0] = 1.0 / v if abs(v) > 1e-6 else 0
            else:
                surfs[i][1] = v
        sp = dict(spec); sp["surfaces"] = [tuple(s) for s in surfs]
        return sp

    hf = spec["half_field"]

    def resid(x, fno):
        sp = make(x)
        s = System(sp)
        try:
            f = s.efl()
            s.surf[-1]["t"] = s.bfd() + x[-1]
            s.set_fno(fno)
        except (ZeroDivisionError, FloatingPointError, ValueError):
            return np.full(17, 50.0)
        r = [(f - spec["f"]) * 2.0, max(0, 6 - s.surf[-1]["t"]) * 10, max(0, s.surf[-1]["t"] - 80)]
        # 縁の厚さ（光が通る高さで 0.4mm 以上）
        try:
            e = edge_thickness(s, ray_heights(s, hf))
        except (ValueError, FloatingPointError):
            e = -5
        e = max(e, -5) if e == e else -5
        r.append(max(0, 0.4 - e) * 20)
        # ゆがみ（四隅で 3% を超える分）を抑える
        t = math.radians(hf)
        zep, _ = s.entrance_pupil()
        Dc = np.array([[0, math.sin(t), math.cos(t)]])
        Qc, okc = s.trace(np.array([[0, 0, zep]]) - Dc * (zep + 50), Dc, WAVES["G"])
        dist = abs(Qc[0, 1]) / (f * math.tan(t)) - 1 if okc[0] else 0.2
        r.append(min(max(0, abs(dist) - 0.03) * 30, 50))
        for frac in (0.0, 0.5, 0.75, 1.0):
            for w in ("R", "G", "B"):
                q, alive = spot(s, hf * frac, WAVES[w], n=16)
                rr = rms(q) if alive.sum() > 8 else float("nan")
                r.append((rr if rr == rr else 2.0) * 1000 / (40 if frac < 0.9 else 80) * (spec.get("center_weight", 1.0) if frac == 0.0 else 1.0))
        return np.array(r, dtype=float)

    target = spec["fno"]
    steps = [f for f in (4.0, 2.8, 2.0, 1.8, 1.6, 1.5) if f > target] + [target]
    for fno in steps:
        res = least_squares(lambda v: resid(v, fno), x, bounds=(lo, hi), diff_step=1e-3, max_nfev=rounds, x_scale="jac")
        x = res.x
        print(f"F{fno}: cost {res.cost:.1f}", flush=True)
        for R, t, nd, vd in make(x)["surfaces"]:
            print(f"    F{fno} " + ('"STOP"' if R == "STOP" else f"{R:.3f}") + f", {t:.3f}, {nd}, {vd}", flush=True)
    sp = make(x)
    s = System(sp)
    print("整えたあと（LENSES に写す。最後の間隔は確かめるときに決め直す）：")
    for R, t, nd, vd in sp["surfaces"]:
        Rs = '"STOP"' if R == "STOP" else f"{R:.3f}"
        print(f"            ({Rs}, {t:.3f}, {nd}, {vd}),")
    print(report(key, sp)[0])


def swift(key, spec, s):
    lines = [f"        // {spec['name']}（scripts/lens_check.py で確かめた値）"]
    for i, (R, t, nd, vd) in enumerate(spec["surfaces"]):
        surf = s.surf[i]
        t = surf["t"]
        r = "0" if R == "STOP" else f"{R}"
        sd = s.stop_radius if surf["stop"] else surf["sd"]
        lines.append(f"        .init(radius: {r}, thickness: {t:.3f}, nd: {nd}, vd: {vd}, semiDiameter: {sd:.3f}, isStop: {'true' if surf['stop'] else 'false'}),")
    return "\n".join(lines)


def swift_file():
    """App/Camera/LensPrescriptions.swift を作る（処方・確かめた像面までの距離・有効半径・絞りの半径）"""
    names = {"gauss50": "gauss50", "triplet50": "triplet50", "petzval85": "petzval85", "tele85": "tele85", "retro28": "retro28"}
    out = ["import Foundation", "",
           "// scripts/lens_check.py --swift-file で作った（手で直さない）。処方はその型に似せた自前の近似で、実在の製品の処方ではない。",
           "// 有効半径は「開放の軸上の光と、画面の 0.6（広角は 0.75）の光が全部通る大きさ」、絞りの半径は開放の F 値から、最後の間隔は軸上の緑のスポットが最小になる所。",
           "extension LensDesign {"]
    for key, spec in LENSES.items():
        txt, s = report(key, spec)
        out.append("    /// " + txt.splitlines()[0].split(": ", 1)[1])
        for line in txt.splitlines()[1:]:
            out.append("    ///" + line)
        out.append(f"    static let {names[key]} = LensDesign(focal: {spec['f']}, maxAperture: {spec['fno']}, stops: {spec['stops']}, blades: {spec['blades']}, halfField: {spec['half_field']}, surfaces: [")
        for i, (R, t, nd, vd) in enumerate(spec["surfaces"]):
            surf = s.surf[i]
            r = "0" if R == "STOP" else f"{float(R):.3f}"
            sd = s.stop_radius if surf["stop"] else surf["sd"]
            stop = ", isStop: true" if surf["stop"] else ""
            out.append(f"        Surface(radius: {r}, thickness: {surf['t']:.3f}, nd: {nd}, vd: {vd}, semiDiameter: {sd:.3f}{stop}),")
        out.append("    ])")
        out.append("")
    out[-1] = "}"
    return "\n".join(out) + "\n"



if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--swift-file":
        sys.stdout.write(swift_file())
        sys.exit(0)
    if len(sys.argv) > 2 and sys.argv[1] == "--optimize":
        optimize(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 400, float(sys.argv[4]) if len(sys.argv) > 4 else None)
        sys.exit(0)
    for key, spec in LENSES.items():
        txt, s = report(key, spec)
        print(txt)
        if "--swift" in sys.argv:
            print(swift(key, spec, s))

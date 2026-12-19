"""見本の画面（design/mocks の SVG）の被写体を、利用者の写真に入れ替えた仮の画面を作る。
python3 -I birds.py <写真> → work/shot-1.png, shot-2.png, shot-3.png（1320×2868）"""
import base64, io, re, sys
from pathlib import Path
import numpy as np
from PIL import Image
import cairosvg

HERE = Path(__file__).resolve().parent
MOCKS = HERE.parent / "mocks"
_im = Image.open(sys.argv[1]).convert("RGB")
src = np.asarray(_im.resize((2000, round(_im.height * 2000 / _im.width)), Image.LANCZOS))  # 下の切り出しは幅 2000 の座標

def two_birds():
    """2 羽とも入る 3:4。上の壁を折り返して足す（写真は横長で、縦が足りないため）。"""
    crop = src[:, 470:1470]
    need = 1000 * 4 // 3 - crop.shape[0]
    wall = np.pad(crop[:185], ((need, 0), (0, 0), (0, 0)), mode="symmetric")[:need]
    return Image.fromarray(np.concatenate([wall, crop]))

def one_bird():
    """右の 1 羽に寄った 9:16（録画の画面用）。"""
    return Image.fromarray(src[:, 880:1513])

def uri(im, w):
    im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
    buf = io.BytesIO(); im.save(buf, "JPEG", quality=90)
    return "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode()

def swap(name, clip, im, out):
    svg = (MOCKS / f"iphone-large-{name}.svg").read_text()
    x, y, w, h = map(float, re.search(rf'<clipPath id="{clip}"><rect x="(\S+)" y="(\S+)" width="(\S+)" height="(\S+)"/>', svg).groups())
    pat = re.compile(rf'<g clip-path="url\(#{clip}\)">.*?\n</g>', re.S)
    assert pat.search(svg), name
    img = f'<g clip-path="url(#{clip})"><image x="{x}" y="{y}" width="{w}" height="{h}" preserveAspectRatio="xMidYMid slice" href="{uri(im, 1320)}"/>\n</g>'
    svg = pat.sub(lambda m: img, svg, count=1)
    cairosvg.svg2png(bytestring=svg.encode(), write_to=str(HERE / "work" / out), output_width=1320, output_height=2868)

swap("S-01", "clipp", two_birds(), "shot-1.png")
swap("S-02-rec", "clipv", one_bird(), "shot-2.png")
swap("S-01-look", "clipp", two_birds(), "shot-3.png")

"""シミュレータの場面（StoreDemo）でプレビューの代わりに出す画像を作る。
python3 demo.py <鳥の写真> → demo/1.jpg（写真・3:4）, 2.jpg（録画・9:16）, 4.jpg（書類・3:4）, 5.jpg（QR・3:4）。3 は 1 と同じ。
書類と QR は描いた絵（中身は架空）。書類の四隅は CameraModel.applyStoreDemo の DocQuad と同じ値。"""
import sys
from pathlib import Path
import numpy as np
import qrcode
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent / "demo"
W, H = 1500, 2000

def birds(path):
    im = Image.open(path).convert("RGB")
    src = np.array(im.resize((2000, round(im.height * 2000 / im.width)), Image.LANCZOS))   # 下の切り出しは幅 2000 の座標
    # モニターに出ている表示（文字）を、左右の画面の色でなだらかに塗って消す
    left = src[948:, 770:800].mean(axis=1, keepdims=True)
    right = src[948:, 1268:1284].mean(axis=1, keepdims=True)
    t = np.linspace(0, 1, 1262 - 806)[None, :, None] ** 2
    patch = src.astype(float)
    patch[948:, 806:1262] = left * (1 - t) + right * t
    mask = np.zeros(src.shape[:2], np.uint8)
    mask[952:, 810:1258] = 255
    m = np.asarray(Image.fromarray(mask).filter(ImageFilter.GaussianBlur(5)), float)[..., None] / 255
    src = (patch * m + src * (1 - m)).astype(np.uint8)
    crop = src[:, 470:1470]
    need = 1000 * 4 // 3 - crop.shape[0]
    wall = np.pad(crop[:185], ((need, 0), (0, 0), (0, 0)), mode="symmetric")[:need]   # 縦が足りない分、上の壁を折り返して足す
    Image.fromarray(np.concatenate([wall, crop])).resize((W, H), Image.LANCZOS).save(OUT / "1.jpg", quality=92)
    one = Image.fromarray(src[:, 880:1513])
    one.resize((1125, round(one.height * 1125 / one.width)), Image.LANCZOS).save(OUT / "2.jpg", quality=92)

def desk():
    """木の机（横の木目）。"""
    rng = np.random.default_rng(7)
    rows = np.cumsum(rng.normal(0, 0.4, H))[:, None]
    grain = rows + rng.normal(0, 1.5, (H, W))
    base = np.array([172, 132, 92], float) + grain[..., None] * np.array([1.0, 0.9, 0.7])
    yy, xx = np.mgrid[0:H, 0:W]
    light = 1.08 - 0.25 * (((xx - W * 0.35) / W) ** 2 + ((yy - H * 0.3) / H) ** 2)
    return Image.fromarray(np.clip(base * light[..., None], 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))

def lerp(a, b, t): return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)

def paper():
    im = desk()
    q = [(0.17, 0.83), (0.84, 0.86), (0.88, 0.17), (0.12, 0.14)]   # 左上・右上・右下・左下（原点は左下）
    tl, tr, br, bl = [(x * W, (1 - y) * H) for x, y in q]
    sh = Image.new("L", im.size, 0)
    ImageDraw.Draw(sh).polygon([(x + 14, y + 22) for x, y in (tl, tr, br, bl)], fill=110)
    im = Image.composite(Image.new("RGB", im.size, (40, 28, 18)), im, sh.filter(ImageFilter.GaussianBlur(18)))
    d = ImageDraw.Draw(im)
    d.polygon([tl, tr, br, bl], fill=(246, 244, 238))
    def at(u, v): return lerp(lerp(tl, tr, u), lerp(bl, br, u), v)
    d.line([at(0.1, 0.09), at(0.55, 0.09)], fill=(60, 60, 64), width=14)          # 見出し
    for i in range(16):                                                            # 本文の線（文字は描かない）
        v = 0.17 + i * 0.045
        end = 0.9 if i % 5 != 4 else 0.52
        d.line([at(0.1, v), at(end, v)], fill=(150, 150, 156), width=6)
    im.filter(ImageFilter.GaussianBlur(0.6)).save(OUT / "4.jpg", quality=92)

def qr():
    im = desk()
    card = Image.new("RGB", (760, 980), (250, 249, 245))
    code = qrcode.make("https://example.com/menu", box_size=16, border=2).convert("RGB").resize((560, 560), Image.NEAREST)
    card.paste(code, (100, 110))
    d = ImageDraw.Draw(card)
    for i, w in enumerate((420, 300)):
        d.line([(380 - w // 2, 760 + i * 60), (380 + w // 2, 760 + i * 60)], fill=(170, 170, 176), width=10)
    card = card.rotate(-4, expand=True, resample=Image.BICUBIC, fillcolor=(0, 0, 0))
    mask = Image.new("L", (760, 980), 255).rotate(-4, expand=True)
    x, y = (W - card.width) // 2, 420
    sh = Image.new("L", im.size, 0)
    sh.paste(mask.point(lambda v: v * 110 // 255), (x + 14, y + 22))
    im = Image.composite(Image.new("RGB", im.size, (40, 28, 18)), im, sh.filter(ImageFilter.GaussianBlur(18)))
    im.paste(card, (x, y), mask)
    im.filter(ImageFilter.GaussianBlur(0.5)).save(OUT / "5.jpg", quality=92)

birds(sys.argv[1]); paper(); qr()

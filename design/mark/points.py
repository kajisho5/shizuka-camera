"""Sotto のしるしの粒の位置（App/Screens/BrandMark.swift と同じ並べ方）を points.json に書き出す。
python3 points.py → points.json（Blender の render.py が読む）"""
import math, random, sys
from PIL import Image, ImageDraw, ImageFont
FONT='/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc'
def poisson(cands, mind, R):
    # 候補を混ぜて、近すぎない点だけ残す（格子で近所を探す）
    R.shuffle(cands); cell=mind/math.sqrt(2); grid={}; out=[]
    for (x,y) in cands:
        gx,gy=int(x/cell),int(y/cell); ok=True
        for i in range(gx-2,gx+3):
            for j in range(gy-2,gy+3):
                q=grid.get((i,j))
                if q and (q[0]-x)**2+(q[1]-y)**2<mind*mind: ok=False;break
            if not ok:break
        if ok: grid[(gx,gy)]=(x,y); out.append((x,y))
    return out
def build():
    R=random.Random(7128); pts=[]
    def ring(r0,r1,mind,size):
        c=[]
        for _ in range(int(40000*(r1*r1-r0*r0)/0.01)):
            a=R.random()*2*math.pi; r=math.sqrt(r0*r0+R.random()*(r1*r1-r0*r0)); c.append((0.5+math.cos(a)*r,0.5+math.sin(a)*r))
        return [(x,y,size) for x,y in poisson(c,mind,R)]
    pts+=ring(0.425,0.455,0.0085,0.0042)
    pts+=ring(0.360,0.368,0.0075,0.0034)
    # 左上の光の弧
    c=[]
    for _ in range(4000):
        a=(198+R.random()*56)*math.pi/180; r=0.318+(R.random()-.5)*0.006; c.append((0.5+math.cos(a)*r,0.5+math.sin(a)*r))
    pts+=[(x,y,0.003) for x,y in poisson(c,0.0075,R)]
    W=480; img=Image.new('L',(W,W),255); d=ImageDraw.Draw(img); f=ImageFont.truetype(FONT,100)
    bb=d.textbbox((0,0),'Sotto',font=f); tw,th=bb[2]-bb[0],bb[3]-bb[1]
    d.text(((W-tw)/2-bb[0],(W-th)/2-bb[1]),'Sotto',font=f,fill=0)
    px=img.load(); c=[((x+R.random())/W,(y+R.random())/W) for y in range(W) for x in range(W) if px[x,y]<128]
    pts+=[(x,y,0.0033) for x,y in poisson(c,0.0056,R)]
    return pts
import json
R=random.Random(3); out=[]
for (x,y,r) in build():
    out.append([round(x,5),round(y,5),round(r*(0.85+0.3*R.random()),5),R.randrange(3)])
json.dump(out,open('points.json','w')); print(len(out))

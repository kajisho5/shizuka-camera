// X（旧 Twitter）で告知する動画を作る（白とローズ。App Store の画像と同じ色と画面）。
// 画面は design/store/shots/*.png（シミュレータで撮った実際の画面）。端末の枠は実物に似せない汎用の角丸。
// 使い方：node design/store/x-promo.js [ja|en] [square|wide]  → design/store/x/sotto-<lang>-<shape>.mp4
// 1 コマずつ画像にしてから ffmpeg でまとめる（H.264・30fps・無音の音声トラック付き）。
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path'), os = require('os');

const lang = process.argv[2] || 'ja';
const shape = process.argv[3] || 'square';
const [W, H] = shape === 'wide' ? [1920, 1080] : [1080, 1080];
const FPS = 30, SECONDS = 15;
const root = path.resolve(__dirname, '../..');
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const lens = b64('design/mark/sotto-lens-light-clear-2400.png');
const shots = [1, 2, 4, 3].map(n => b64(`design/store/shots/${n}.png`));
const font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const copy = {
  ja: { open: ['ProRAW も、48MP も。', 'シャッター音なしで。'], scenes: ['ペットも、<br>驚かせずに。', '発表会も、<br>静かに残す。', '書類は、<br>まっすぐ PDF に。', '写りも、<br>選べる。'],
        name: 'Sotto カメラ', foot: '無音のまま、画質はそのまま。<br>App Store で配信中' },
  en: { open: ['ProRAW. 48MP.', 'No shutter sound.'], scenes: ["Won't startle<br>your pets.", 'Quiet at<br>the recital.', 'Documents,<br>straight to PDF.', 'Choose<br>your look.'],
        name: 'Sotto Camera', foot: 'Silent, at full quality.<br>Available on the App Store' },
}[lang];

// 0〜3 秒：レンズと題。3〜11 秒：画面 4 枚（2 秒ずつ）。11〜15 秒：名前。
const html = `<!DOCTYPE html><html><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:#f6efeb;color:#2a2424;font-family:${font}}
.abs{position:absolute}.phone{position:absolute;border-radius:62px;padding:12px;background:#1b1818;box-shadow:0 0 0 3px #4a4343,0 30px 70px rgba(42,36,36,.30)}
.phone img{display:block;width:100%;border-radius:52px}</style>
<div class="abs" style="inset:0;background:radial-gradient(ellipse 70% 60% at 50% 60%,#fff 0,#fff 45%,rgba(255,255,255,0) 100%)"></div>
<img id="lens" class="abs" src="${lens}">
<div id="open" class="abs" style="left:0;right:0;text-align:center"><h1 style="font:700 ${W > H ? 92 : 84}px/1.3 ${font}">${copy.open[0]}<br>${copy.open[1]}</h1></div>
${shots.map((s, i) => `<div id="p${i}" class="phone"><img src="${s}"></div>`).join('')}
<div id="cap" class="abs" style="text-align:left"><p id="num" style="font:700 40px ${font};color:#a8485a"></p><h2 id="capt" style="font:700 ${W > H ? 80 : 70}px/1.3 ${font};margin-top:10px"></h2></div>
<div id="end" class="abs" style="left:0;right:0;text-align:center"><h1 style="font:700 96px ${font}">${copy.name}</h1>
<p style="font:400 44px/1.5 ${font};color:#6b5f5c;margin-top:24px">${copy.foot}</p></div>
<script>
const W=${W},H=${H},wide=W>H,caps=${JSON.stringify(copy.scenes)};
const ease=x=>x<0?0:x>1?1:x<.5?4*x*x*x:1-Math.pow(-2*x+2,3)/2, clamp=x=>Math.max(0,Math.min(1,x));
const $=id=>document.getElementById(id);
window.frame=t=>{
  // レンズ：はじめは中央に大きく、画面の場面では後ろに薄く、最後にまた中央へ
  const L=$('lens'); let size, op, cx=W/2, cy;
  const a=ease(clamp(t/1.2)), b=ease(clamp((t-2.6)/.8)), c=ease(clamp((t-10.6)/.9));
  size=(wide?620:560)*(0.9+0.1*a); op=a; cy=H*(wide?0.34:0.33);
  if(t>2.6){ size=size+(H*1.5-size)*b; op=1-0.85*b; cx=W/2+(wide?W*0.18:0)*b; cy=cy+(H*0.55-cy)*b; }
  if(t>10.6){ size=H*1.5+((wide?520:500)-H*1.5)*c; op=0.15+0.85*c; cx=W/2+(wide?W*0.18:0)*(1-c); cy=H*0.55+(H*0.33-H*0.55)*c; }
  L.style.width=size+'px'; L.style.left=(cx-size/2)+'px'; L.style.top=(cy-size/2)+'px'; L.style.opacity=op;
  L.style.transform='rotate('+(t*4)+'deg)';
  const O=$('open'); O.style.top=(H*(wide?0.62:0.63))+'px'; O.style.opacity=clamp((t-.5)/.6)*(1-clamp((t-2.5)/.4));
  O.style.transform='translateY('+(20*(1-ease(clamp((t-.5)/.8))))+'px)';
  // 画面 4 枚
  const ph=wide?820:760, pw=ph*1320/2868+24;
  for(let i=0;i<4;i++){
    const s=3+2*i, inn=ease(clamp((t-s)/.6)), out=ease(clamp((t-s-1.75)/.5)), P=$('p'+i);
    const x0=wide?W*0.56:W*0.53, x=x0+(1-inn)*W*0.5-out*W*0.6;
    P.style.width=pw+'px'; P.style.left=x+'px'; P.style.top=(H-ph)/2+(wide?40:70)+'px';
    P.style.opacity=(t>=s-.05&&t<s+2.4)?1:0; P.style.transform='rotate('+(i%2?2.5:-2.5)+'deg)';
  }
  const k=Math.floor((t-3)/2), C=$('cap'), local=(t-3)-2*k;
  if(t>=3&&t<11){
    C.style.display='block'; C.style.left=(wide?W*0.1:64)+'px'; C.style.width=(wide?W*0.42:W*0.46)+'px'; C.style.top=(H*(wide?0.36:0.30))+'px';
    $('num').textContent='0'+(k+1); $('capt').innerHTML=caps[k];
    C.style.opacity=clamp(local/.4)*(1-clamp((local-1.7)/.3)); C.style.transform='translateY('+(16*(1-ease(clamp(local/.5))))+'px)';
  } else C.style.display='none';
  const E=$('end'); E.style.top=(H*(wide?0.6:0.6))+'px'; E.style.opacity=clamp((t-11.3)/.6);
  E.style.transform='translateY('+(20*(1-ease(clamp((t-11.3)/.8))))+'px)';
};
</script></html>`;

(async () => {
  const outDir = path.join(__dirname, 'x');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'sotto-x-'));
  fs.mkdirSync(outDir, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
  await p.setContent(html, { waitUntil: 'load' });
  await p.evaluate(() => document.fonts.ready);
  const n = FPS * SECONDS;
  for (let i = 0; i < n; i++) {
    await p.evaluate(t => window.frame(t), i / FPS);
    await p.screenshot({ path: path.join(tmp, String(i).padStart(4, '0') + '.png') });
  }
  await p.evaluate(t => window.frame(t), 12.5);
  await p.screenshot({ path: path.join(outDir, `sotto-${lang}-${shape}-cover.png`) });
  await b.close();
  const out = path.join(outDir, `sotto-${lang}-${shape}.mp4`);
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(FPS), '-i', path.join(tmp, '%04d.png'),
    '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo', '-shortest',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-profile:v', 'high', '-crf', '18', '-preset', 'slow',
    '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', out]);
  fs.rmSync(tmp, { recursive: true, force: true });
  console.log(out, (fs.statSync(out).size / 1e6).toFixed(1) + 'MB');
})();

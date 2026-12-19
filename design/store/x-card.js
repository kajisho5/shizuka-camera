// X に付ける告知の画像（16:9、1600×900）。node design/store/x-card.js → design/store/x/sotto-ja-card.png
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../..');
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const W = 1600, H = 900, font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const html = `<!DOCTYPE html><html><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:#f6efeb;color:#2a2424;font-family:${font}}</style>
<div style="position:absolute;inset:0;background:radial-gradient(ellipse 60% 70% at 72% 55%,#fff 0,#fff 40%,rgba(255,255,255,0) 100%)"></div>
<img src="${b64('design/mark/sotto-lens-light-clear-2400.png')}" style="position:absolute;width:1100px;left:${W*0.72-550}px;top:${H*0.55-550}px;opacity:.22">
<div style="position:absolute;left:96px;top:170px;width:920px">
<p style="font:700 34px ${font};color:#a8485a;letter-spacing:.04em">シャッター音なしのカメラ</p>
<h1 style="font:700 72px/1.3 ${font};margin-top:22px">ProRAW も、48MP も。<br>音を立てずに。</h1>
<p style="font:400 36px/1.6 ${font};color:#6b5f5c;margin-top:34px">前後のカメラの同時撮影、4K ビデオ、<br>書類の PDF まで。</p>
<p style="font:700 52px ${font};margin-top:58px">Sotto カメラ</p>
<p style="font:400 30px ${font};color:#6b5f5c;margin-top:10px">App Store で配信中</p></div>
<div style="position:absolute;left:1040px;top:70px;width:372px;border-radius:58px;padding:12px;background:#1b1818;box-shadow:0 0 0 3px #4a4343,0 30px 70px rgba(42,36,36,.30);transform:rotate(3deg)">
<img src="${b64('design/store/shots/1.png')}" style="display:block;width:100%;border-radius:48px"></div></html>`;
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
  await p.setContent(html, { waitUntil: 'load' }); await p.evaluate(() => document.fonts.ready);
  const out = path.join(__dirname, 'x/sotto-ja-card.png');
  await p.screenshot({ path: out }); await b.close(); console.log(out);
})();

// App Store のスクリーンショットを作る（白とローズ。最初の 3 枚はレンズの絵でつながる。1290×2796、日本語と英語）。
// 画面は design/store/shots/1.png〜5.png（ビルドの実機のスクリーンショット）を使う。
// 5 枚そろっていれば store/screenshots/ に、足りなければ「画面は仮」の札を付けて design/store/work/preview/ に書く。
// 使い方：node design/store/compose.js
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../..');
const W = 1290, H = 2796;
const font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const copy = {
  ja: [['シャッター音なしで、<br>そっと撮る。', '写真もビデオも、音を鳴らしません'], ['発表会も、<br>静かに残す。', '4K ビデオ・録画しながら写真'],
    ['写りを選ぶ。', '肌色・青空・年代の写り'], ['書類は、<br>まっすぐ PDF に。', '四隅を見つけて、自動で補正'], ['QR も文字も、<br>そのまま読む。', 'バーコードにも対応']],
  'en-US': [['No shutter sound.<br>Just the photo.', 'Photos and video, silently'], ['Quiet at<br>the recital.', '4K video · stills while recording'],
    ['Choose your look.', 'Skin tones, blue skies, decade looks'], ['Documents,<br>straight to PDF.', 'Finds the corners and flattens the page'], ['Reads QR codes<br>and text.', 'Barcodes too']],
};
const stand = ['design/store/work/shot-1.png', 'design/store/work/shot-2.png', 'design/store/work/shot-3.png', 'design/mocks/iphone-large-S-04.png', 'design/mocks/iphone-large-S-01-qr.png'];
const real = [1, 2, 3, 4, 5].map(n => fs.existsSync(path.join(root, `design/store/shots/${n}.png`)));
const allReal = real.every(Boolean);
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const shots = real.map((r, i) => b64(r ? `design/store/shots/${i + 1}.png` : stand[i]));
// 検索結果に並ぶ最初の 3 枚は、レンズの絵が横にまたがって 1 つの絵に見える（利用者の決定 2026-12-18）。4・5 枚目も同じ組み方。
const lensFile = ['design/mark/sotto-lens-light-clear-2400.png', 'design/mark/sotto-lens-light-clear.png'].find(f => fs.existsSync(path.join(root, f)));
const lens = b64(lensFile);
const left = [120, 245, 370, 120, 370], tilt = [-3, 0, 3, -3, 3];
const page = (lang, i) => `<!DOCTYPE html><html lang="${lang}"><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:#f6efeb;color:#2a2424;font-family:${font}}</style>
<div style="position:absolute;left:${-i * W}px;top:0;width:${3 * W}px;height:${H}px;background:radial-gradient(ellipse 60% 46% at 50% 80%,#fff 0,#fff 55%,rgba(255,255,255,0) 100%)"></div>
${i < 3 ? `<img src="${lens}" style="position:absolute;width:3000px;left:${W * 1.5 - 1500 - i * W}px;top:1330px">` : ''}
${real[i] ? '' : `<div style="position:absolute;right:40px;top:40px;font:500 34px ${font};color:#fff;background:#a8485a;padding:6px 22px;border-radius:8px">画面は仮</div>`}
<div style="position:absolute;left:90px;right:60px;top:150px"><p style="font:700 60px ${font};color:#a8485a">0${i + 1}</p>
<h1 style="font:700 106px/1.24 ${font};margin-top:14px">${copy[lang][i][0]}</h1>
<p style="font:400 52px/1.5 ${font};color:#6b5f5c;margin-top:30px">${copy[lang][i][1]}</p></div>
<div style="position:absolute;left:${left[i]}px;top:900px;width:800px;border-radius:104px;padding:18px;background:#1b1818;box-shadow:0 0 0 4px #4a4343,0 40px 90px rgba(42,36,36,.35);transform:rotate(${tilt[i]}deg)">
<img src="${shots[i]}" style="width:100%;display:block;border-radius:88px"></div></html>`;
(async () => {
  const out = allReal ? path.join(root, 'store/screenshots') : path.join(__dirname, 'work/preview');
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
  for (const lang of Object.keys(copy)) {
    fs.mkdirSync(path.join(out, lang), { recursive: true });
    for (let i = 0; i < 5; i++) { await p.setContent(page(lang, i)); await p.screenshot({ path: path.join(out, lang, `0${i + 1}.png`) }); }
  }
  await b.close();
  console.log(allReal ? 'store/screenshots に書いた（本番用）' : `画面が足りない（${real.map((r, i) => r ? '' : i + 1).filter(Boolean).join('・')} 枚目）。仮の見本を design/store/work/preview に書いた`);
})();

// App Store のスクリーンショットを作る（方向 A：白とローズ。1290×2796、日本語と英語）。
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
const page = (lang, i) => `<!DOCTYPE html><html lang="${lang}"><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:#fff;color:#2a2424;font-family:${font}}</style>
<div style="position:absolute;left:0;right:0;top:0;height:1460px;background:#faf5f2;border-radius:0 0 50% 50%/0 0 14% 14%"></div>
${real[i] ? '' : `<div style="position:absolute;right:40px;top:40px;font:500 34px ${font};color:#fff;background:#a8485a;padding:6px 22px;border-radius:8px">画面は仮</div>`}
<div style="position:absolute;left:80px;right:80px;top:185px;text-align:center"><h1 style="font:700 106px/1.25 ${font}">${copy[lang][i][0]}</h1>
<p style="font:400 52px/1.5 ${font};color:#6b5f5c;margin-top:34px">${copy[lang][i][1]}</p></div>
<div style="position:absolute;left:205px;top:740px;width:880px;border-radius:114px;padding:19px;background:#1b1818;box-shadow:0 30px 80px rgba(42,36,36,.18)">
<img src="${shots[i]}" style="width:100%;display:block;border-radius:96px"></div></html>`;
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

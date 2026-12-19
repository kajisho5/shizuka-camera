// App Store の「ヘッダー」と「検索結果」に入れる画像を作る（iOS 27 からの creative assets。日本語と英語）。
// 寸法と安全な範囲は Apple の仕様どおり：
//   ヘッダー 3840×1646（PNG）、安全な範囲 1646×661（x 1097, y 493）
//   検索結果 3840×2560（PNG）、安全な範囲 2168×1030（x 836, y 765）
//   https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications
// 決まり：価格・URL・© を入れない。大事なものは安全な範囲の中。文は短く、言語ごとに。
//   https://developer.apple.com/app-store/asset-best-practices/
// 使い方：node design/store/assets.js          → store/creative/<言語>/header.png・search.png
//         node design/store/assets.js --guide  → 安全な範囲の線を重ねた確認用を design/store/work/creative/ に
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../..');
const guide = process.argv.includes('--guide');
const font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const lens = b64('design/mark/sotto-lens-light-clear-2400.png');
const shot = n => b64(`design/store/shots/${n}.png`);
const copy = {
  ja: { h: 'シャッター音なしで、<br>そっと撮る。', s: '写真もビデオも、音を鳴らしません' },
  'en-US': { h: 'No shutter sound.<br>Just the photo.', s: 'Photos and video, silently' },
};
const phone = (n, x, y, w, deg) => `<div style="position:absolute;left:${x}px;top:${y}px;width:${w}px;border-radius:${w * .13}px;padding:${w * .0225}px;background:#1b1818;box-shadow:0 0 0 ${w * .005}px #4a4343,0 ${w * .05}px ${w * .11}px rgba(42,36,36,.35);transform:rotate(${deg}deg)"><img src="${shot(n)}" style="width:100%;display:block;border-radius:${w * .11}px"></div>`;
const base = (W, H, lang, body, safe) => `<!DOCTYPE html><html lang="${lang}"><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:#f6efeb;color:#2a2424;font-family:${font}}h1,p{white-space:nowrap}</style>
<div style="position:absolute;inset:0;background:radial-gradient(ellipse 46% 70% at 50% 50%,#fff 0,#fff 45%,rgba(255,255,255,0) 100%)"></div>${body}
${guide ? `<div style="position:absolute;left:${safe[0]}px;top:${safe[1]}px;width:${safe[2]}px;height:${safe[3]}px;outline:6px dashed #0a84ff"></div>` : ''}</html>`;
const kinds = {
  // ヘッダー：安全な範囲の中にレンズと 1 行の言葉。両わきの画面は切れてもよい飾り。
  header: { W: 3840, H: 1646, safe: [1097, 493, 1646, 661], body: (c, en) => `
${phone(1, 190, 250, 700, -5)}${phone(3, 2950, 250, 700, 5)}
<img src="${lens}" style="position:absolute;left:1085px;top:503px;width:640px">
<div style="position:absolute;left:1770px;top:493px;height:661px;display:flex;flex-direction:column;justify-content:center">
<h1 style="font:700 ${en ? 98 : 92}px/1.26 ${font}">${c.h}</h1><p style="font:400 46px/1.5 ${font};color:#6b5f5c;margin-top:26px">${c.s}</p></div>` },
  // 検索結果：何のアプリかをそのまま言う。画面（鳥の写真とシャッター）は安全な範囲の中。
  search: { W: 3840, H: 2560, safe: [836, 765, 2168, 1030], body: (c, en) => `
<img src="${lens}" style="position:absolute;left:-560px;top:1560px;width:2300px">
${phone(1, 2090, 300, 900, 4)}
<div style="position:absolute;left:880px;top:765px;height:1030px;display:flex;flex-direction:column;justify-content:center">
<h1 style="font:700 ${en ? 122 : 114}px/1.26 ${font}">${c.h}</h1><p style="font:400 60px/1.5 ${font};color:#6b5f5c;margin-top:36px">${c.s}</p></div>` },
};
(async () => {
  const out = guide ? path.join(__dirname, 'work/creative') : path.join(root, 'store/creative');
  const b = await chromium.launch();
  for (const [name, k] of Object.entries(kinds)) {
    const p = await b.newPage({ viewport: { width: k.W, height: k.H }, deviceScaleFactor: 1 });
    for (const lang of Object.keys(copy)) {
      fs.mkdirSync(path.join(out, lang), { recursive: true });
      await p.setContent(base(k.W, k.H, lang, k.body(copy[lang], lang !== 'ja'), k.safe));
      await p.screenshot({ path: path.join(out, lang, `${name}.png`) });
    }
    await p.close();
  }
  await b.close();
  console.log(out + ' に書いた');
})();

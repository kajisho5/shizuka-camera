// 共有したときに出る画像（1200×630）と、検索・ホーム画面用の小さいアイコンを作る。
// 使い方：node site/src/og/make.js（Playwright と Chromium が要る）。出力は site/public。
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../../..');
const out = path.join(root, 'site/public');
const b64 = f => fs.readFileSync(path.join(root, f)).toString('base64');
const lens = b64('design/mark/sotto-lens-light-clear.png');
const icon = b64('site/public/icon.png');
const copy = {
  ja: { lang: 'ja', kicker: 'SILENT CAMERA FOR iPHONE', h1: '寝顔を、<br>起こさずに。', sub: 'シャッターの音を鳴らさずに撮れる、<br>iPhone のカメラ。' },
  en: { lang: 'en', kicker: 'SILENT CAMERA FOR iPHONE', h1: 'Capture the moment.<br>Keep the quiet.', sub: 'Photos and video on iPhone,<br>with no shutter sound.' },
};
const page = c => `<!DOCTYPE html><html lang="${c.lang}"><head><meta charset="utf-8"><style>
*{box-sizing:border-box;margin:0}
body{width:1200px;height:630px;background:#fff;color:#2a2424;font-family:"Noto Sans CJK JP","Noto Sans JP",sans-serif;position:relative;overflow:hidden}
.wash{position:absolute;right:-140px;top:-190px;width:860px;height:1010px;border-radius:50%;background:#faf5f2}
.lens{position:absolute;right:36px;top:55px;width:520px;height:520px}
.text{position:absolute;left:84px;top:0;bottom:0;width:600px;display:flex;flex-direction:column;justify-content:center}
.brand{position:absolute;left:84px;top:60px;display:flex;align-items:center;gap:14px;font-weight:700;font-size:30px;letter-spacing:.02em}
.brand img{width:48px;height:48px;border-radius:11px}
.kicker{font-size:19px;letter-spacing:.2em;color:#a8485a;margin:44px 0 20px}
h1{font-weight:700;line-height:1.22;letter-spacing:.01em;font-size:${c.lang === 'ja' ? 84 : 60}px}
.sub{font-size:27px;line-height:1.6;color:#6b5f5c;margin-top:26px}
</style></head><body>
<div class="wash"></div>
<img class="lens" src="data:image/png;base64,${lens}">
<div class="brand"><img src="data:image/png;base64,${icon}">Sotto</div>
<div class="text"><p class="kicker">${c.kicker}</p><h1>${c.h1}</h1><p class="sub">${c.sub}</p></div>
</body></html>`;
(async () => {
  const br = await chromium.launch();
  for (const k of Object.keys(copy)) {
    const p = await br.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
    await p.setContent(page(copy[k]));
    await p.screenshot({ path: path.join(out, `og-${k}.png`) });
    await p.close();
  }
  // 小さいアイコン（検索結果・タブ・ホーム画面）。元は 256px の icon.png なので、それより大きくはしない
  for (const s of [48, 96, 180, 192]) {
    const p = await br.newPage({ viewport: { width: s, height: s }, deviceScaleFactor: 1 });
    await p.setContent(`<body style="margin:0;background:#fff"><img src="data:image/png;base64,${icon}" style="width:${s}px;height:${s}px;display:block">`);
    await p.screenshot({ path: path.join(out, `icon-${s}.png`) });
    await p.close();
  }
  await br.close();
})();

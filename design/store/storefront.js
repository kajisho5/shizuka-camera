// App Store での見え方の見本（検索結果のカードと、製品ページのいちばん上）。確かめるための絵で、どこにも出さない。
// 名前・サブタイトルは store/metadata.json、画像は store/screenshots/ja。価格は 1,000 円（docs/05 §7）。
// 使い方：node design/store/storefront.js
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../..');
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const meta = JSON.parse(fs.readFileSync(path.join(root, 'store/metadata.json'), 'utf8')).localizations.ja;
const icon = b64('site/public/icon.png');
const shots = [1, 2, 3, 4, 5].map(n => b64(`store/screenshots/ja/0${n}.png`));
const font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const css = `*{box-sizing:border-box;margin:0}body{width:402px;background:#fff;color:#000;font-family:${font};padding-bottom:24px}
.ic{border-radius:22.5%;box-shadow:0 0 0 .5px rgba(0,0,0,.12);display:block}.get{background:#eeeef0;color:#0a7aff;font-weight:700;border-radius:99px;text-align:center}
.sub{color:#8a8a8e}.bar{height:54px;display:flex;align-items:center;padding:0 16px;font-size:17px}`;
const search = `<style>${css}</style>
<div class="bar"><div style="flex:1;height:36px;border-radius:10px;background:#eeeef0;display:flex;align-items:center;padding:0 10px;color:#000;font-size:16px"><span class="sub" style="margin-right:6px">⌕</span>無音カメラ</div></div>
<div style="padding:10px 16px 0;display:flex;align-items:center;gap:12px">
 <img class="ic" src="${icon}" width="62" height="62">
 <div style="flex:1;min-width:0"><div style="font-size:16px;font-weight:500">Sotto カメラ</div><div class="sub" style="font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${meta.subtitle}</div></div>
 <div class="get" style="font-size:14px;padding:5px 15px">¥1,000</div></div>
<div style="display:flex;gap:8px;padding:14px 16px 0">${shots.slice(0, 3).map(s => `<img src="${s}" style="width:118px;border-radius:10px;box-shadow:0 0 0 .5px rgba(0,0,0,.15)">`).join('')}</div>`;
const header = `<style>${css}</style>
<div class="bar" style="color:#0a7aff">‹ 検索</div>
<div style="padding:4px 20px 0;display:flex;gap:16px">
 <img class="ic" src="${icon}" width="118" height="118">
 <div style="flex:1;min-width:0;display:flex;flex-direction:column"><div style="font-size:21px;font-weight:700;line-height:1.25">Sotto カメラ</div>
 <div class="sub" style="font-size:14px;margin-top:3px;line-height:1.35">${meta.subtitle}</div>
 <div style="margin-top:auto"><span class="get" style="display:inline-block;background:#0a7aff;color:#fff;font-size:15px;padding:5px 18px">¥1,000</span></div></div></div>
<div style="display:flex;margin:18px 20px 0;padding:10px 0;border-top:.5px solid #d9d9dc;border-bottom:.5px solid #d9d9dc;text-align:center">
 ${[['年齢', '4+', '歳'], ['カテゴリ', '◎', '写真／ビデオ'], ['言語', 'JA', '日本語'], ['サイズ', '—', 'MB']].map((c, i) => `<div style="flex:1;${i ? 'border-left:.5px solid #d9d9dc' : ''}"><div class="sub" style="font-size:10px;font-weight:700">${c[0]}</div><div style="font-size:19px;font-weight:700;color:#6c6c70;margin:3px 0 1px">${c[1]}</div><div class="sub" style="font-size:11px">${c[2]}</div></div>`).join('')}</div>
<div style="display:flex;gap:10px;padding:18px 20px 0;overflow:hidden">${shots.map(s => `<img src="${s}" style="width:228px;flex:none;border-radius:18px;box-shadow:0 0 0 .5px rgba(0,0,0,.15)">`).join('')}</div>`;
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 402, height: 400 }, deviceScaleFactor: 3 });
  for (const [name, html] of [['storefront-search', search], ['storefront-header', header]]) {
    await p.setContent(`<!DOCTYPE html><html lang="ja"><meta charset="utf-8">${html}</html>`);
    await p.screenshot({ path: path.join(__dirname, name + '.png'), fullPage: true });
  }
  await b.close();
})();

// App Store のスクリーンショットの方向 3 案を、比べられる 1 枚にする（画面は仮：design/mocks の古い見本）。
// 使い方：node design/store/directions.js
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = path.resolve(__dirname, '../..');
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(path.join(root, f)).toString('base64');
const shots = ['design/mocks/iphone-large-S-01.png', 'design/mocks/iphone-large-S-02-rec.png', 'design/mocks/iphone-large-S-01-look.png'].map(b64);
const lens = b64('design/mark/sotto-lens-light-clear.png');
const copy = [['シャッター音なしで、<br>そっと撮る。', '写真もビデオも、音を鳴らしません'], ['発表会も、<br>静かに残す。', '4K ビデオ・録画しながら写真'], ['写りを選ぶ。', '肌色・青空・年代の写り']];
const W = 1320, H = 2868;
const font = "'Noto Sans CJK JP','Noto Sans JP',sans-serif";
const phone = (src, w, extra = '') => `<div style="width:${w}px;border-radius:${w * 0.13}px;padding:${w * 0.022}px;background:#1b1818;box-shadow:0 30px 80px rgba(42,36,36,.18);${extra}"><img src="${src}" style="width:100%;display:block;border-radius:${w * 0.11}px"></div>`;
const tag = `<div style="position:absolute;right:40px;top:40px;font:500 34px ${font};color:#fff;background:#a8485a;padding:6px 22px;border-radius:8px;z-index:9">画面は仮</div>`;
const A = i => `<div class="f" style="background:#fff;color:#2a2424">${tag}
  <div style="position:absolute;left:0;right:0;top:0;height:1500px;background:#faf5f2;border-radius:0 0 50% 50%/0 0 14% 14%"></div>
  <div style="position:absolute;left:100px;right:100px;top:190px;text-align:center"><h1 style="font:700 108px/1.25 ${font}">${copy[i][0]}</h1><p style="font:400 54px/1.5 ${font};color:#6b5f5c;margin-top:36px">${copy[i][1]}</p></div>
  <div style="position:absolute;left:210px;top:760px">${phone(shots[i], 900)}</div></div>`;
const B = i => `<div class="f" style="background:#0b0a0a;color:#fff">${tag}
  <img src="${shots[i]}" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover">
  <div style="position:absolute;left:0;right:0;top:0;height:1100px;background:linear-gradient(#0b0a0a 30%,rgba(11,10,10,.85) 62%,rgba(11,10,10,0))"></div>
  <div style="position:absolute;left:96px;right:96px;top:200px"><p style="font:500 40px ${font};letter-spacing:.2em;color:#e9a9b4">SILENT CAMERA</p><h1 style="font:700 108px/1.22 ${font};margin-top:30px">${copy[i][0]}</h1><p style="font:400 54px/1.5 ${font};color:#d8d0cd;margin-top:32px">${copy[i][1]}</p></div></div>`;
const C = i => `<div class="f" style="background:#f3ece8;color:#2a2424">${tag}
  <img src="${lens}" style="position:absolute;width:2300px;left:${810 - i * W}px;top:1500px;opacity:.95">
  <div style="position:absolute;left:96px;right:96px;top:170px"><p style="font:700 64px ${font};color:#a8485a">0${i + 1}</p><h1 style="font:700 108px/1.22 ${font};margin-top:14px">${copy[i][0]}</h1><p style="font:400 54px/1.5 ${font};color:#6b5f5c;margin-top:30px">${copy[i][1]}</p></div>
  <div style="position:absolute;left:${i % 2 ? 330 : 96}px;top:900px;transform:rotate(${i % 2 ? 3 : -3}deg)">${phone(shots[i], 820)}</div></div>`;
const row = (name, note, fn) => `<section><h2>${name}</h2><p class="n">${note}</p><div class="r">${[0, 1, 2].map(fn).join('')}</div></section>`;
const html = `<!DOCTYPE html><html lang="ja"><meta charset="utf-8"><style>*{box-sizing:border-box;margin:0}body{width:1500px;padding:50px;background:#e9e6e3;font-family:${font};color:#222}
h2{font-size:38px}.n{font-size:25px;color:#555;margin:6px 0 22px}section{margin-bottom:60px}
.r{display:flex;gap:25px;height:${H * 0.34 + 4}px}.f{position:relative;width:${W}px;height:${H}px;overflow:hidden;flex:none;zoom:.34;border-radius:40px}</style>
<h1 style="font-size:46px;margin-bottom:40px">App Store のスクリーンショット　方向 3 案（最初の 3 枚）</h1>
${row('A　やわらか（サイトと同じ白とローズ）', '白地に見出し、下に端末。サイトとそろう。おまかせの人に向く', A)}
${row('B　画面いっぱい（黒地）', '撮っている画面を全面に。上に見出しを重ねる。カメラらしさが強い', B)}
${row('C　つながる 3 枚（レンズが横にまたがる）', '検索結果に 3 枚並んだとき、1 つの絵に見える。番号つき', C)}
</html>`;
(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1500, height: 800 }, deviceScaleFactor: 1 }); await p.setContent(html); await p.screenshot({ path: path.join(__dirname, 'directions.png'), fullPage: true }); await b.close(); })();

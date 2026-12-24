// 画面の改善案の見本（2026-12-24。実装前の相談用。同じ日に利用者が 3 つとも承認し、実装した。決まりは design-spec §13）。寸法と並びは近似。
// リポジトリの一番上で：node design/options/2026-12-24-camera/build.js design/store/demo design/options/2026-12-24-camera
const { chromium } = require('playwright');
const path = require('path'), fs = require('fs');
const photos = path.resolve(process.argv[2]), out = path.resolve(process.argv[3]);
const b64 = f => 'data:image/jpeg;base64,' + fs.readFileSync(path.join(photos, f)).toString('base64');
const birds = b64('1.jpg');

const W = 402;                       // 描く画面の幅（pt）
const line = w => `fill="none" stroke="currentColor" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"`;
const S = line(1.7);
// 歯車：歯 8 つの輪郭を計算で描く
const gear = (() => {
  const pt = (r, a) => `${(12 + r * Math.cos(a)).toFixed(2)} ${(12 + r * Math.sin(a)).toFixed(2)}`, t = Math.PI / 4;
  let d = '';
  for (let i = 0; i < 8; i++) { const a = i * t; d += `${i ? 'L' : 'M'}${pt(6.7, a - .27)}L${pt(8.8, a - .17)}L${pt(8.8, a + .17)}L${pt(6.7, a + .27)}`; }
  return `<path d="${d}z" ${line(1.6)}/><circle cx="12" cy="12" r="2.6" ${line(1.6)}/>`;
})();
const I = {
  mute: `<path d="M4 9.5v5h3.2L12 18.6V5.4L7.2 9.5z" fill="currentColor"/><path d="M3.5 3.5l17 17" ${line(2)}/>`,
  gear,
  dots: `<g fill="currentColor"><circle cx="5.5" cy="12" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="18.5" cy="12" r="1.7"/></g>`,
  timer: `<path d="M12 4.2a8 8 0 1 1-6 2.7" ${S}/><path d="M12 4.2v3.2M12 12.4L8.6 9" ${S}/>`,
  torch: `<path d="M8 3.5h8v2.6l-1.8 3V20a.9.9 0 0 1-.9.9h-2.6a.9.9 0 0 1-.9-.9V9.1L8 6.1z" ${S}/><path d="M8 6.1h8M12 12v2.2" ${S}/>`,
  pip: `<rect x="3" y="5" width="18" height="14" rx="2.6" ${S}/><rect x="11.6" y="11.4" width="7" height="5.2" rx="1.2" fill="currentColor"/>`,
  flip: `<path d="M3.6 8.6A1.8 1.8 0 0 1 5.4 6.8h2.3l1.4-2h5.8l1.4 2h2.3a1.8 1.8 0 0 1 1.8 1.8v8.6a1.8 1.8 0 0 1-1.8 1.8H5.4a1.8 1.8 0 0 1-1.8-1.8z" ${S}/><path d="M8 12.4a4 4 0 0 1 7.2-2.1M16 13a4 4 0 0 1-7.2 2.1" ${S}/><path d="M15.6 8.2v2.5h-2.5M8.4 17.2v-2.5h2.5" ${line(1.5)}/>`,
  one: `<rect x="5" y="4.5" width="14" height="15" rx="2.6" ${S}/>`,
  burst: `<rect x="3.6" y="7.6" width="11.6" height="12.4" rx="2.3" ${S}/><path d="M7.6 4.9h8.6a2.3 2.3 0 0 1 2.3 2.3v9.2" ${S}/><path d="M11.4 2.6h7.2a2.3 2.3 0 0 1 2.3 2.3v8" ${S}/>`,
  moon: `<path d="M19.4 14.6A8 8 0 0 1 9.4 4.6a8 8 0 1 0 10 10z" ${S}/>`,
  long: `<circle cx="12" cy="12" r="8" ${S} stroke-dasharray="1.6 3.1"/><path d="M12 7.6V12l3 1.8" ${S}/>`,
  best: `<path d="M12 3.8l2.4 5 5.5.7-4 3.8 1 5.4-4.9-2.6-4.9 2.6 1-5.4-4-3.8 5.5-.7z" ${S}/>`,
  pano: `<path d="M3 6.4c6 1.8 12 1.8 18 0v11.2c-6-1.8-12-1.8-18 0z" ${S}/>`,
  check: `<path d="M5 12.6l4.6 4.6L19 7.4" ${line(2.4)}/>`,
  arrow: `<path d="M12 4v15M6 13.4l6 6 6-6" ${line(2.2)}/>`,
};
const icon = (n, s = 22, extra = '') => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" style="display:block;${extra}">${I[n]}</svg>`;

const css = `
*{box-sizing:border-box;margin:0;padding:0}
body{width:440px;background:#F2F2F4;color:#111;font-family:'Noto Sans CJK JP',sans-serif;-webkit-font-smoothing:antialiased}
.page{padding:22px 19px 20px}
h1{font-size:21px;line-height:1.4;font-weight:700;letter-spacing:-.01em}
.tag{display:flex;align-items:baseline;gap:8px;margin:16px 0 8px;font-size:15px;font-weight:700}
.tag span{font-weight:400;font-size:13px;color:#4A4A50;line-height:1.5}
.screen{position:relative;width:${W}px;background:#000;color:#fff;overflow:hidden;border-radius:18px}
.abs{position:absolute}
.photo{position:absolute;left:0;width:${W}px;background-image:url(${birds});background-size:${W}px auto}
.glass{background:#171718;border:1px solid #3A3A3C}
.cap{position:absolute;display:flex;align-items:center;justify-content:center;border-radius:999px;font-weight:600;font-size:15px;white-space:nowrap}
.rnd{position:absolute;display:flex;align-items:center;justify-content:center;border-radius:50%}
.new{background:#fff;color:#000;border:0}
.dash{position:absolute;border:1.5px dashed #8E8E93;border-radius:999px;display:flex;align-items:center;justify-content:center;font-size:12px;color:#C7C7CC}
.menu{position:absolute;background:rgba(38,38,40,.96);border:1px solid #48484A;border-radius:24px;padding:8px 0;color:#fff}
.row{display:flex;align-items:center;height:44px;padding:0 18px 0 12px;font-size:17px;gap:10px;white-space:nowrap}
.row i{width:20px;flex:none}
.row small{font-size:12px;color:#C7C7CC;margin-left:2px}
.off{color:#8E8E93}
.note{font-size:13px;line-height:1.65;color:#2B2B30;margin-top:10px}
`;
const zoomRow = (y, left) => `
  <div class="cap glass" style="left:95px;top:${y - 22}px;width:212px;height:44px"></div>
  ${['0.5', '1×', '2', '4'].map((t, i) => `<div class="abs" style="left:${101 + i * 50}px;top:${y - 18}px;width:50px;height:36px;border-radius:18px;display:flex;align-items:center;justify-content:center;font-size:14.5px;font-weight:${i === 1 ? 700 : 500}">${t}</div>`).join('')}
  <div class="cap glass" style="right:16px;top:${y - 17}px;width:58px;height:34px">写り</div>${left}`;
const modeRow = (y, on, names) => {
  const w = 219, x = (W - w) / 2;
  return `<div class="cap glass" style="left:${x}px;top:${y - 22}px;width:${w}px;height:44px"></div>` +
    names.map((t, i) => `<div class="abs" style="left:${x + 6 + i * 69}px;top:${y - 17}px;width:69px;text-align:center;font-size:15px;font-weight:${t === on ? 700 : 500};color:${t === on ? '#fff' : '#BFBFC2'}">${t}<div style="width:4px;height:4px;border-radius:2px;margin:2px auto 0;background:${t === on ? '#fff' : 'transparent'}"></div></div>`).join('');
};
const shutterRow = y => `
  <div class="abs" style="left:16px;top:${y - 24}px;width:48px;height:48px;border-radius:11px;border:1.5px solid #fff;background:url(${birds}) center 62%/76px auto"></div>
  <div class="rnd" style="left:${W / 2 - 39}px;top:${y - 39}px;width:78px;height:78px;border:4px solid #fff"><div style="width:64px;height:64px;border-radius:50%;background:#fff"></div></div>
  <div class="rnd glass" style="right:16px;top:${y - 24}px;width:48px;height:48px">${icon('flip', 26)}</div>`;

// 案 1：撮り方のボタン
const bottom = (photoH, left, over, cut) => `<div class="screen" style="height:${photoH + cut}px">
  <div class="photo" style="top:0;height:${photoH}px;background-position:0 -${536 - photoH}px"></div>
  ${zoomRow(photoH + 35, left(photoH + 35))}${modeRow(photoH + 95, '写真', ['書類', '写真', 'ビデオ'])}${shutterRow(photoH + 167)}${over(photoH + 35)}</div>`;
const kinds = [['one', '1 枚', '', true], ['burst', '連写', 'シャッターを長押し'], ['moon', 'ナイトモード', ''], ['long', '長時間露光', ''], ['best', 'ベストショット', ''], ['pano', 'パノラマ', '']];
const p1 = `<div class="page"><h1>案1　撮り方のボタンを、倍率の左に出す</h1>
  <div class="tag">いま<span>「HEIF」を押した先の、いちばん下にある</span></div>
  ${bottom(54, y => `<div class="dash" style="left:16px;top:${y - 17}px;width:64px;height:34px">空き</div>`, () => '', 216)}
  <div class="tag">案<span>押すと一覧が出て、選んだ撮り方がボタンに残る</span></div>
  ${bottom(292, y => `<div class="cap glass" style="left:16px;top:${y - 17}px;width:64px;height:34px;border:1.5px solid #fff">1 枚</div>`,
    y => `<div class="menu" style="left:16px;top:${y - 22 - 10 - 282}px;width:262px">${kinds.map(k => `<div class="row"><i>${k[3] ? icon('check', 18) : ''}</i>${icon(k[0], 22)}<span>${k[1]}</span>${k[2] ? `<small>${k[2]}</small>` : ''}</div>`).join('')}</div>`, 216)}
  <p class="note">ビデオでは、同じ場所で「通常・スロー・空間ビデオ」などを選ぶ。そのぶん「HEIF」の中は短くなる。</p></div>`;

// 案 2：使えないボタンを消さない
const topBar = (btns, extra = '', h = 74, fmt = '4K 30') => `<div class="screen" style="height:${h}px">
  <div class="abs" style="left:16px;top:26px">${icon('mute', 22)}</div>
  <div class="cap glass" style="left:44px;top:21px;width:76px;height:32px">${fmt}</div>
  ${btns}${extra}</div>`;
const rb = (n, right, o = 1) => `<div class="rnd glass" style="right:${right}px;top:17px;width:40px;height:40px"><span style="opacity:${o}">${icon(n, 22)}</span></div>`;
const cap = t => `<div style="font-size:13px;color:#4A4A50;margin:8px 0 4px">${t}</div>`;
const menu2 = `<div class="menu" style="right:18px;top:64px;width:300px">
  <div class="row"><i></i>${icon('pip', 22)}<span>同時</span></div>
  <div class="row off"><i></i>${icon('torch', 22)}<span>ライト</span><small style="color:#A1A1A6">背面カメラで使えます</small></div></div>`;
const p2 = `<div class="page"><h1>案2　使えないボタンは、消さずに薄く</h1>
  <div class="tag">いま<span>前面カメラにすると、ボタンが別のものに替わる</span></div>
  ${cap('ビデオ・背面カメラ（「…」の中に 同時 と ライト）')}${topBar(rb('dots', 66) + rb('gear', 18))}
  ${cap('ビデオ・前面カメラ（「…」が消えて 同時 だけに）')}${topBar(rb('pip', 66) + rb('gear', 18))}
  <div class="tag">案<span>いつも同じ場所に同じボタン。使えない理由も出す</span></div>
  ${cap('ビデオ・前面カメラで「…」を押したところ')}${topBar(rb('dots', 66) + rb('gear', 18), `<div class="photo" style="top:74px;height:150px;background-position:0 -190px"></div>` + menu2, 224)}
  <p class="note">右下のカメラの切り替えも同じ。スローや空間ビデオのように背面だけで撮るときは、消さずに薄く残し、押すと理由を出す。</p></div>`;

// 案 3：横に持ったときの知らせ
const k = 0.46, LW = 874 * k, LH = 402 * k, off = (402 - LW) / 2;
const at = (x, y) => [y * k, (402 - x) * k];
const put = (x, y, html, turn = false) => { const [a, b] = at(x, y); return `<div class="abs" style="left:${a}px;top:${b}px;transform:translate(-50%,-50%)${turn ? ' rotate(-90deg)' : ''};white-space:nowrap">${html}</div>`; };
const pill = (t, w, h = 15) => `<div class="glass" style="width:${w * k}px;height:${h}px;border-radius:9px;font-size:7.2px;font-weight:600;display:flex;align-items:center;justify-content:center">${t}</div>`;
const land = notice => `<div class="screen" style="width:402px;height:${LH + 1}px;background:#000">
  <div class="abs" style="left:${114 * k}px;top:0;width:${536 * k}px;height:${LH + 1}px;background:url(${birds}) 50% 50%/${536 * k}px auto"></div>
  ${put(27, 84, icon('mute', 15))}${put(98, 84, pill('HEIF 24MP', 98), true)}${put(178, 84, pill('4:3', 46), true)}${put(314, 84, icon('dots', 15))}${put(364, 84, icon('gear', 15))}
  ${['0.5', '1×', '2', '4'].map((t, i) => put(126 + i * 50, 682, `<span style="font-size:8px;font-weight:${i === 1 ? 700 : 500}">${t}</span>`)).join('')}${put(357, 682, '<span style="font-size:7.6px;font-weight:700">写り</span>')}
  ${['書類', '写真', 'ビデオ'].map((t, i) => put(132 + i * 69, 738, `<span style="font-size:7.6px;font-weight:${i === 1 ? 700 : 500};color:${i === 1 ? '#fff' : '#BFBFC2'}">${t}</span>`, true)).join('')}
  ${put(201, 806, `<div class="rnd" style="position:static;width:36px;height:36px;border:2px solid #fff"><div style="width:28px;height:28px;border-radius:50%;background:#fff"></div></div>`)}
  ${put(362, 806, icon('flip', 17))}${put(40, 806, `<div style="width:22px;height:22px;border-radius:5px;border:1px solid #fff;background:url(${birds}) center 62%/36px auto"></div>`)}${notice}</div>`;
const nb = (style) => `<div class="abs" style="${style};background:rgba(20,20,22,.86);border-radius:9px;padding:4px 9px;font-size:9.5px;font-weight:600;white-space:nowrap">AE/AF ロック中・タップで解除</div>`;
const p3 = `<div class="page"><h1>案3　横に持ったら、知らせも横向きに</h1>
  <div class="tag">いま<span>記号は回るが、知らせの文字は横倒しのまま</span></div>
  ${land(nb(`left:${114 * k + 17}px;top:${LH / 2}px;transform:translate(-50%,-50%) rotate(-90deg)`))}
  <div class="tag">案<span>持った向きの、上の真ん中に出す</span></div>
  ${land(nb(`left:${(114 + 268) * k}px;top:8px;transform:translateX(-50%)`))}
  <p class="note">「保存できませんでした」「熱いので…」などの注意も同じ向きに出る。縦に持ったときは、いまのまま。</p></div>`;

(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 440, height: 100 }, deviceScaleFactor: 3 });
  for (const [n, html] of [['1-shooting', p1], ['2-buttons', p2], ['3-notice', p3]]) {
    await p.setContent(`<meta charset="utf-8"><style>${css}</style>${html}`); await p.evaluate(() => document.fonts.ready);
    const wide = await p.evaluate(() => [...document.querySelectorAll('h1,.tag,.note,.row,.cap')].filter(e => e.scrollWidth > e.clientWidth + 1).map(e => e.textContent.trim().slice(0, 30)));
    await p.screenshot({ path: path.join(out, `${n}.jpg`), fullPage: true, type: 'jpeg', quality: 90 });
    console.log(n, await p.evaluate(() => document.body.scrollHeight), wide.length ? 'はみ出し: ' + wide.join(' / ') : 'はみ出しなし');
  }
  await b.close();
})();

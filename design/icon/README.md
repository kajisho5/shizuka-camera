# アプリのアイコン（B：白い鏡筒のレンズ）

利用者が 3 案（A：リアルな黒いレンズ／B：白い鏡筒のレンズ／C：線と面だけ）から B を選んだ（2026-12-10）。

- 部品は Blender 4.0.2 で描く：`blender -b -P lens.py -- B ring.png ring` と `blender -b -P lens.py -- B glass.png glass`（1024px、背景は透明）。
- `.icon` は fresnel 0.2.2 でまとめる：`npx fresnel-icon build spec.json -o AppIcon.icon`。できたものを `App/AppIcon.icon` に置く。
- 背景はライトが明るい灰色、ダークが暗い灰色のグラデーション。ガラスのつやは iOS が足す。
- `appearances.png` は fresnel の近似の見本（6 つの見え方）。実機の見え方とは違うことがある。

## 2 つ目のアイコン（2026-12-12。ロゴのレンズに合わせた）

利用者の指示「iPhone のロゴが反映されてなくない？」で、ホーム画面のアイコンを LP とアプリのロゴ（design/mark の本物らしいレンズ）に合わせた。

- アイコンに文字は入れないので、名前の輪の刻印（Sotto・SILENT）を外して描く：
  `NOTEXT=1 NOPAPER=1 TRANSPARENT=1 SAMPLES=384 blender -b -P design/mark/render_lens.py -- light lens-raw.png 1024`
- 透明の余白を切って、1024 の 82% に縮めて真ん中に置く（`v2/lens.png`）。
- `.icon` は fresnel 0.2.2：`npx fresnel-icon build v2/spec.json -o AppIcon.icon`（層は 1 つ、背景は前と同じ灰色のグラデーション）。できたものを `App/AppIcon.icon` に置く。
- `v2/appearances.png` は fresnel の近似の見本（6 つの見え方）。実機の見え方とは違うことがある。

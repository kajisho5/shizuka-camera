# アプリのアイコン（B：白い鏡筒のレンズ）

利用者が 3 案（A：リアルな黒いレンズ／B：白い鏡筒のレンズ／C：線と面だけ）から B を選んだ（2026-12-10）。

- 部品は Blender 4.0.2 で描く：`blender -b -P lens.py -- B ring.png ring` と `blender -b -P lens.py -- B glass.png glass`（1024px、背景は透明）。
- `.icon` は fresnel 0.2.2 でまとめる：`npx fresnel-icon build spec.json -o AppIcon.icon`。できたものを `App/AppIcon.icon` に置く。
- 背景はライトが明るい灰色、ダークが暗い灰色のグラデーション。ガラスのつやは iOS が足す。
- `appearances.png` は fresnel の近似の見本（6 つの見え方）。実機の見え方とは違うことがある。

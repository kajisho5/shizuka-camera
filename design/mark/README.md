# Sotto のしるし（Blender）

- `points.py`：粒の位置を作って `points.json` に書く（App/Screens/BrandMark.swift と同じ並べ方。近すぎる粒を置かない）。
- `render.py`：Blender（Cycles）で、少し盛り上がったインクの滴として描く。
  `SAMPLES=128 blender -b -P render.py -- light|dark 出力.png 1024`
- `sotto-mark-light.png` / `sotto-mark-dark.png`：描いた結果（1024 × 1024）。
- `render_solid.py`：粒を使わない形（つやのある輪と弧と「Sotto」の文字、Noto Serif CJK Regular）。
  `SAMPLES=128 blender -b -P render_solid.py -- light|dark 出力.png 1024`
- `sotto-solid-light.png` / `sotto-solid-dark.png`：その結果（1024 × 1024）。
- `render_lens.py`：正面から見たカメラのレンズ（鏡筒・磨いた金属の輪・「Sotto」「SILENT」を刻んだ名前の輪・ねじの段・前玉と 2 枚目のガラス・9 枚の絞りの羽根）。
  撮影用の光る板（カメラには写らない）で照らし、ガラスに四角い照り返しと、しるしの弧の照り返しを作る。字の間かくは、字の並びを 1 つの文字列として測って決める。
  `SAMPLES=640 blender -b -P render_lens.py -- light|dark 出力.png 1024`（1 枚 10 分ほど、4 コア）
- `sotto-lens-light.png` / `sotto-lens-dark.png`：その結果（1024 × 1024）。明るい方は白い鏡筒（アプリのアイコンと同じ）、暗い方は黒のアルマイト。

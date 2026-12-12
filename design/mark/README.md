# Sotto のしるし（Blender）

- `points.py`：粒の位置を作って `points.json` に書く（App/Screens/BrandMark.swift と同じ並べ方。近すぎる粒を置かない）。
- `render.py`：Blender（Cycles）で、少し盛り上がったインクの滴として描く。
  `SAMPLES=128 blender -b -P render.py -- light|dark 出力.png 1024`
- `sotto-mark-light.png` / `sotto-mark-dark.png`：描いた結果（1024 × 1024）。
- `render_solid.py`：粒を使わない形（つやのある輪と弧と「Sotto」の文字、Noto Serif CJK Regular）。
  `SAMPLES=128 blender -b -P render_solid.py -- light|dark 出力.png 1024`
- `sotto-solid-light.png` / `sotto-solid-dark.png`：その結果（1024 × 1024）。
- `render_lens.py`：正面から見たカメラのレンズの形（白か黒のローレットの鏡筒、名前の輪に「Sotto」と「SILENT」、コーティングのあるガラスに弧の照り返し）。
  `SAMPLES=160 blender -b -P render_lens.py -- light|dark 出力.png 1024`
- `sotto-lens-light.png` / `sotto-lens-dark.png`：その結果（1024 × 1024）。

// 写り（F19）の計算。Core Image の Metal カーネル（project.yml の -fcikernel／-cikernel で組み込む）。
// 画素の値は Core Image の作業用の色空間（線形の光の sRGB、0〜1 を超える値もそのまま）で受け取る。
// 大きさ（半径・ずれ）はどれも「この画像の画素」で受け取り、呼ぶ側が画像の辺に対する割合から直す。
#include <CoreImage/CoreImage.h>

extern "C" { namespace coreimage {

// 画面で見る明るさ（ガンマ）と線形の光の行き来。粒とふちの見分けに使う近似（2.2 乗）
static inline float3 toGamma(float3 c) { return pow(max(c, float3(0.0)), float3(1.0 / 2.2)); }
static inline float3 toLinear(float3 c) { return pow(max(c, float3(0.0)), float3(2.2)); }
static inline float maxOf(float3 c) { return max(c.r, max(c.g, c.b)); }

// MARK: - レンズ（奥行きの要らない効果）

// ゆがみ（たる形）。amount は四隅でのずれの割合。四隅を動かさず中央を広げるので、何も写らない所はできない。
// 出力の点 → 入力の点：r_in = r_out × (1 + a·r_out²) / (1 + a)（r は四隅で 1）
float2 lookDistort(float2 center, float halfDiag, float amount, destination dest) {
    float2 d = (dest.coord() - center) / halfDiag;
    float s = (1.0 + amount * dot(d, d)) / (1.0 + amount);
    return center + d * s * halfDiag;
}

// 四隅の暗さ。cos⁴ 則（光が斜めに入るほど暗くなる）の形。tan2 は四隅で指定の段数だけ落ちるように決めた tan²θ
float4 lookVignette(sample_t s, float2 center, float halfDiag, float tan2, destination dest) {
    float2 d = (dest.coord() - center) / halfDiag;
    float c = 1.0 / (1.0 + tan2 * dot(d, d));
    return float4(s.rgb * c * c, s.a);
}

// 色のずれ（倍率の色収差）。赤と青の像の大きさをわずかに変える。amount は四隅でのずれ（中心からの距離に対する割合）
float4 lookChroma(sampler src, float2 center, float amount, destination dest) {
    float2 p = dest.coord();
    float2 d = p - center;
    float4 c = src.sample(src.transform(p));
    float r = src.sample(src.transform(center + d * (1.0 - amount))).r;
    float b = src.sample(src.transform(center + d * (1.0 + amount))).b;
    return float4(r, c.g, b, c.a);
}

// 強い光だけを取り出す（光の筋・輪のもと）。飛んだ所は実際にはもっと明るいはずなので gain で増やす
float4 lookHighlights(sample_t s, float threshold, float gain) {
    float w = smoothstep(threshold, 1.0, maxOf(s.rgb));
    return float4(max(s.rgb, float3(0.0)) * (w * w * (1.0 + gain * w)), 1.0);
}

// 横に伸びる光。中心から離れるほど弱くなる重み（指数）で左右の画素を集める
float4 lookStreak(sampler src, float radius, destination dest) {
    float2 p = dest.coord();
    float3 sum = float3(0.0);
    float wsum = 0.0;
    for (int i = -40; i <= 40; i++) {
        float t = float(i) / 40.0;
        float w = exp(-4.0 * abs(t));
        sum += src.sample(src.transform(p + float2(t * radius, 0.0))).rgb * w;
        wsum += w;
    }
    return float4(sum / wsum, 1.0);
}

// 2 つの画像を重みを付けて足す（にじみ：a·(1−s) + ぼかした a·s、光の筋：a + 筋×色）
float4 lookBlend(sample_t a, sample_t b, float wa, float3 wb) {
    return float4(a.rgb * wa + b.rgb * wb, a.a);
}

// MARK: - 本体

// 粒。画面で見る明るさの上で足し、中くらいの明るさで最大にする。n は 0〜1 の乱数
float4 lookGrain(sample_t s, sample_t n, float amount) {
    float3 g = toGamma(s.rgb);
    float y = clamp(dot(g, float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    float d = (n.r + n.g - 1.0) * amount * 4.0 * y * (1.0 - y);
    return float4(toLinear(g + d), s.a);
}

// MARK: - 背景のボケ（奥行きを使う）

// 明るい所を持ち上げる。t0 より上を 2 次式で増やす：f(y) = y + a·(y − t0)²。色合いは変えない
float4 bokehBoost(sample_t s, float t0, float a) {
    float y = maxOf(s.rgb);
    float f = y > t0 ? y + a * (y - t0) * (y - t0) : y;
    return float4(s.rgb * (f / max(y, 1e-5)), 1.0);
}

// 持ち上げを戻す（f の逆。2 次式なので解ける）。s は透明度を掛けた色
float4 bokehUnboost(sample_t s, float t0, float a) {
    float al = s.a;
    float3 c = s.rgb / max(al, 1e-5);
    float F = maxOf(c);
    float y = F > t0 ? t0 + (sqrt(1.0 + 4.0 * a * (F - t0)) - 1.0) / (2.0 * a) : F;
    return float4(c * (y / max(F, 1e-5)) * al, al);
}

// 奥行き（視差 1/m）→ ボケの円の半径（画素。正は奥、負は手前）。薄いレンズの式は呼ぶ側で scale にまとめてある
float4 bokehCoc(sample_t d, float focus, float scale, float maxBack, float maxFront) {
    float c = clamp((focus - d.r) * scale, -maxFront, maxBack);
    return float4(c, 0.0, 0.0, 1.0);
}

// 奥行きの境目を写真の境目に合わせる。近くて色の近い画素の奥行きを重く平均する
float4 bokehRefine(sampler disp, sampler guide, float step, float sigma, destination dest) {
    float2 p = dest.coord();
    float3 g0 = toGamma(guide.sample(guide.transform(p)).rgb);
    float k = 1.0 / (2.0 * sigma * sigma);
    float sum = 0.0;
    float wsum = 0.0;
    for (int j = -4; j <= 4; j++) {
        for (int i = -4; i <= 4; i++) {
            float2 q = p + float2(float(i), float(j)) * step;
            float3 dg = toGamma(guide.sample(guide.transform(q)).rgb) - g0;
            float w = exp(-dot(dg, dg) * k - float(i * i + j * j) / 18.0);
            sum += disp.sample(disp.transform(q)).r * w;
            wsum += w;
        }
    }
    return float4(sum / max(wsum, 1e-6), 0.0, 0.0, 1.0);
}

// 層に分ける。半径が prev〜mid〜next の山形の重み m を掛けて（色×m、m）を返す。side は奥が +1、手前が −1
float4 bokehLayer(sample_t c, sample_t coc, float side, float prev, float mid, float next) {
    float v = coc.r * side;
    float m = v <= mid ? clamp((v - prev) / (mid - prev), 0.0, 1.0) : clamp((next - v) / (next - mid), 0.0, 1.0);
    return float4(c.rgb * m, m);
}

// ボケの形で集める（1 つの層は同じ半径）。
// shape.x：口径食（四隅で絞りの円が 2 つの円の重なり＝レモン形になる。円のずれ÷半径）、shape.y：横の縮み（1.5 で縦長の楕円）
// profile.x：ふちの輪の強さ、profile.y：ふちへ向かって弱める量
float4 bokehBlur(sampler src, float radius, float2 center, float halfDiag, float2 shape, float2 profile, destination dest) {
    float2 p = dest.coord();
    float2 e = (p - center) / halfDiag * (shape.x * 0.5);
    int R = int(ceil(radius));
    float inv = 1.0 / max(radius, 0.5);
    float4 sum = float4(0.0);
    float wsum = 0.0;
    for (int j = -R; j <= R; j++) {
        for (int i = -R; i <= R; i++) {
            float2 u = float2(float(i) * shape.y, float(j)) * inv;
            float t = max(length(u + e), length(u - e));
            float w = clamp((1.0 - t) * radius + 0.5, 0.0, 1.0);
            if (w > 0.0) {
                float t2 = t * t;
                w *= max(1.0 + profile.x * t2 * t2 * t2 - profile.y * t2, 0.05);
                sum += src.sample(src.transform(p + float2(float(i), float(j)))) * w;
                wsum += w;
            }
        }
    }
    return sum / max(wsum, 1e-5);
}

// 奥から順に重ねる（layer は色×重み と 重み。重みをそのまま不透明度に使う）
float4 bokehOver(sample_t acc, sample_t layer) {
    return acc * (1.0 - clamp(layer.a, 0.0, 1.0)) + layer;
}

// 重みで割って色に戻す。重みが無い所（何も届かなかった所）は fallback の色
float4 bokehNormalize(sample_t acc, sample_t fallback) {
    return acc.a > 1e-3 ? float4(acc.rgb / acc.a, 1.0) : float4(fallback.rgb, 1.0);
}

// ピントの合った所は sharp、奥は back を使う。r1 はいちばん小さい層の半径（そこまでは 2 つを混ぜる）。
// 手前にある物の所は「分からない」として（色×known、known）を返し、あとで周りから埋める
float4 bokehBase(sample_t sharp, sample_t back, sample_t coc, float r1, float rf1) {
    float c = coc.r;
    float af = c > 0.0 ? 1.0 - clamp(c / r1, 0.0, 1.0) : 1.0;
    float known = 1.0 - clamp(-c / rf1, 0.0, 1.0);
    return float4(mix(back.rgb, sharp.rgb, af) * known, known);
}

// 仕上げ。base＝ピントと奥、fill＝手前の物の後ろを周りから埋めた色（重みつき）、front＝手前のボケ（色×不透明度、不透明度）
float4 bokehCompose(sample_t base, sample_t fill, sample_t front, sample_t sharp) {
    float3 known = base.a > 1e-3 ? base.rgb / base.a : sharp.rgb;
    float3 hidden = fill.a > 1e-3 ? fill.rgb / fill.a : sharp.rgb;
    float3 under = mix(hidden, known, clamp(base.a, 0.0, 1.0));
    float fa = clamp(front.a, 0.0, 1.0);
    return float4(front.rgb + under * (1.0 - fa), 1.0);
}

} }

// フィルム（F70）の計算。Core Image の Metal カーネル（project.yml の -fcikernel で組み込む。LookKernels.metal と同じ）。
// 流れ：光（線形の光の量）→ ハレーション → ネガ（層ごとの濃度）→ 粒 → スキャン（反転）→ 画面の線形の光。
// 濃度は 0〜4 くらいの値を色の面に入れて運ぶ（作業用の形式は半精度の浮動小数なので切れない）。
#include <CoreImage/CoreImage.h>

extern "C" { namespace coreimage {

static inline float filmLogistic(float x) { return 1.0 / (1.0 + exp(-x)); }

// 0〜1 の乱数（座標と種から決まる。同じ値からは同じ値）
static inline float filmHash(float2 p, float seed) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031 + seed * 0.1373);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// ハレーションのもと：しきい値を超えた光の量（フィルムの奥で跳ね返る分）
float4 filmGlowSource(sample_t s, float threshold, float gain) {
    float3 e = max(s.rgb - float3(threshold), float3(0.0));
    return float4(e * gain, 1.0);
}

// 光に、にじんだ光を色の重みで足す（赤い層がいちばん受ける）
float4 filmAdd(sample_t a, sample_t b, float3 w) {
    return float4(a.rgb + b.rgb * w, a.a);
}

// ネガ（またはリバーサル）を作る。
// 光の量 × gain を、層ごとの感じ方（rowR・rowG・rowB。色の重なり）で 3 つの層の露光にし、
// 特性曲線 D = dMin + range × σ(k × (log10 E − x0)) で濃度にする（リバーサルは露光が多いほど薄くなる）。
// σ の形で、足（暗い所の立ち上がり）・直線部（傾き＝ガンマ）・肩（明るい所の頭打ち）をまとめて表す
float4 filmNegative(sample_t s, float gain, float3 rowR, float3 rowG, float3 rowB,
                    float3 dMin, float3 range, float3 k, float3 x0, float reversal) {
    float3 c = max(s.rgb, float3(0.0)) * gain;
    float3 e = max(float3(dot(rowR, c), dot(rowG, c), dot(rowB, c)), float3(1.0e-6));
    float3 x = log10(e);
    float3 t = float3(filmLogistic(k.r * (x.r - x0.r)), filmLogistic(k.g * (x.g - x0.g)), filmLogistic(k.b * (x.b - x0.b)));
    if (reversal > 0.5) t = float3(1.0) - t;
    return float4(dMin + range * t, 1.0);
}

// 粒。像は粒でできている：画素ごとに、いちばん近い粒（ます目ごとに 1 つ、位置は乱数）の中心の濃度を使う
// （粒より細かいところは描かれない）。粒ごとに、現像された銀・色素の数の揺れ（二項分布の近似）を足す。
// 揺れは濃度の中ほどで最大、ネガの地（dMin）と最も濃い所で 0。amount は中ほどでの濃度の揺れの大きさ。
// 層ごとに粒の位置は別（白黒は 1 つの層なので同じ粒を 3 つの面に入れる）
float4 filmGrain(sampler src, float cell, float3 amount, float3 dMin, float3 range, float mono, destination dest) {
    float2 g = dest.coord() / cell;
    float2 base = floor(g);
    float3 outD = float3(0.0);
    int layers = mono > 0.5 ? 1 : 3;
    for (int c = 0; c < layers; c++) {
        float seed = float(c) * 17.13 + 1.0;
        float best = 1.0e9;
        float2 bestCell = base;
        float2 bestPt = g;
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                float2 id = base + float2(float(i), float(j));
                float2 pt = id + float2(filmHash(id, seed + 1.7), filmHash(id, seed + 5.3));
                float2 v = pt - g;
                float d2 = dot(v, v);
                if (d2 < best) { best = d2; bestCell = id; bestPt = pt; }
            }
        }
        float4 at = src.sample(src.transform(bestPt * cell));
        float d = c == 0 ? at.r : (c == 1 ? at.g : at.b);
        float lo = c == 0 ? dMin.r : (c == 1 ? dMin.g : dMin.b);
        float r = c == 0 ? range.r : (c == 1 ? range.g : range.b);
        float a = c == 0 ? amount.r : (c == 1 ? amount.g : amount.b);
        float q = clamp((d - lo) / max(r, 0.001), 0.0, 1.0);
        // 2 つの乱数の和（山形。ばらつき約 0.41）を、ばらつき 1 に直す
        float n = (filmHash(bestCell, seed + 9.1) + filmHash(bestCell, seed + 3.7) - 1.0) / 0.408;
        float v = d + n * a * 2.0 * sqrt(q * (1.0 - q));
        if (c == 0) outD.r = v; else if (c == 1) outD.g = v; else outD.b = v;
    }
    if (layers == 1) outD = float3(outD.r);
    return float4(outD, 1.0);
}

// スキャン。ネガ：層ごとに地（dLo）を黒、濃い所（dHi）を白にして読み（反転）、S 字のトーンを当てて画面の値にする。
// リバーサル：光を透かして見る（透過率 10^−(D − dLo)。地が白）。
// そのあと色の釣り合い（balance）と彩度。出力は画面の線形の光
float4 filmScan(sample_t s, float3 dLo, float3 dHi, float contrast, float pivot, float shape, float lift,
                float saturation, float3 balance, float reversal) {
    float3 d = s.rgb;
    float3 lin;
    if (reversal > 0.5) {
        lin = pow(float3(10.0), -(d - dLo));
    } else {
        float3 p = clamp((d - dLo) / max(dHi - dLo, float3(0.001)), 0.0, 1.0);
        float lo = filmLogistic(-contrast * pivot);
        float hi = filmLogistic(contrast * (1.0 - pivot));
        float3 y = float3(filmLogistic(contrast * (p.r - pivot)), filmLogistic(contrast * (p.g - pivot)), filmLogistic(contrast * (p.b - pivot)));
        y = clamp((y - float3(lo)) / (hi - lo), 0.0, 1.0);
        y = pow(y, float3(shape));
        y = float3(lift) + (1.0 - lift) * y;
        lin = pow(y, float3(2.2));
    }
    lin *= balance;
    float l = dot(lin, float3(0.2126, 0.7152, 0.0722));
    lin = max(float3(l) + (lin - float3(l)) * saturation, float3(0.0));
    return float4(lin, 1.0);
}

// 強さ：フィルムの画（a）と、元の光（b）を混ぜる
float4 filmMix(sample_t a, sample_t b, float s) {
    return float4(mix(max(b.rgb, float3(0.0)), a.rgb, s), 1.0);
}

} }

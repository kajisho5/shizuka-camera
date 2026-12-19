// レンズ（計算）F71 の Core Image の Metal カーネル（project.yml の -fcikernel で組み込む。LookKernels.metal と同じ）。
// 点の広がり（PSF）は光線を追って作った表（atlas）から読む。表は像の高さ（fields 段）ごとに G×G のます目で、
// 赤・緑・青の重みを色の面に入れてある。ます目の横は円の接線の向き（サジタル）、縦は中心から外の向き（メリジオナル）。
#include <CoreImage/CoreImage.h>

extern "C" { namespace coreimage {

// ゆがみ（光線を追った主光線の高さから決めた式）。出力の点 → 入力の点：r_in = r_out × (k0 + a·r_out² + b·r_out⁴)（r は四隅で 1）
float2 lensWarp(float2 center, float halfDiag, float k0, float a, float b, destination dest) {
    float2 d = (dest.coord() - center) / halfDiag;
    float r2 = dot(d, d);
    float s = k0 + a * r2 + b * r2 * r2;
    return center + d * s * halfDiag;
}

// 点の広がりで集める。radius は表のます目の端（H ます）が何画素か。
// 出力の点 p の光は、元の点 p − o から o だけずれて届いた光の和（o の重みは p の像の高さの表。隣の 2 段を混ぜる）。
// 色ごとに重みが違う（色のにじみ・色ごとのピントのずれ）。透明度（層の重み）は緑の重みで集める
float4 lensPSF(sampler src, sampler atlas, float radius, float hcells, float fields, float2 center, float halfDiag, destination dest) {
    float2 p = dest.coord();
    float2 d = p - center;
    float len = length(d);
    float2 dir = len > 1.0e-3 ? d / len : float2(0.0, 1.0);
    float2 tang = float2(-dir.y, dir.x);
    float ff = clamp(len / halfDiag * (fields - 1.0), 0.0, fields - 1.0);
    float f0 = floor(ff);
    float f1 = min(f0 + 1.0, fields - 1.0);
    float t = ff - f0;
    float G = 2.0 * hcells + 1.0;
    float step = max(radius / hcells, 1.0e-3);
    int H = int(hcells);
    float4 sum = float4(0.0);
    float3 wsum = float3(0.0);
    for (int j = -H; j <= H; j++) {
        for (int i = -H; i <= H; i++) {
            float2 o = float2(float(i), float(j)) * step;
            float lu = dot(o, tang) / step + hcells;
            float lv = dot(o, dir) / step + hcells;
            if (lu < 0.0 || lv < 0.0 || lu > G - 1.0 || lv > G - 1.0) continue;
            float3 w0 = atlas.sample(atlas.transform(float2(f0 * G + lu + 0.5, lv + 0.5))).rgb;
            float3 w1 = atlas.sample(atlas.transform(float2(f1 * G + lu + 0.5, lv + 0.5))).rgb;
            float3 w = mix(w0, w1, t);
            if (w.r + w.g + w.b <= 0.0) continue;
            float4 c = src.sample(src.transform(p - o));
            sum.rgb += c.rgb * w;
            sum.a += c.a * w.g;
            wsum += w;
        }
    }
    // 光が届かない所（四隅の外など）は元の画素
    if (wsum.g < 1.0e-4) return src.sample(src.transform(p));
    float3 ws = max(wsum, float3(1.0e-4));
    return float4(sum.rgb / ws, sum.a / ws.g);
}

// 周辺の明るさ（光線を追って求めた、口径食と像の側の光の傾きによる落ち）。I(r) = 1 + c1·r² + c2·r⁴ + c3·r⁶（r は四隅で 1）
float4 lensFalloff(sample_t s, float2 center, float halfDiag, float c1, float c2, float c3, destination dest) {
    float2 d = (dest.coord() - center) / halfDiag;
    float r2 = dot(d, d);
    float k = clamp(1.0 + c1 * r2 + c2 * r2 * r2 + c3 * r2 * r2 * r2, 0.0, 1.0);
    return float4(s.rgb * k, s.a);
}

// 強さ：計算した画（a）と元の画（b）を混ぜる
float4 lensMix(sample_t a, sample_t b, float s) {
    return float4(mix(b.rgb, a.rgb, s), 1.0);
}

} }

// 夜（重ね撮り。F41）の計算。Core Image の Metal カーネル（project.yml の -fcikernel で、写りのカーネルと同じ default.metallib に入る）。
// 画素の値は Core Image の作業用の色空間（線形の光の sRGB）で受け取る。
// 重ねた結果は「色×重み、重み」（Core Image の乗算済みアルファと同じ形）で持ち、最後に重みで割る。
#include <CoreImage/CoreImage.h>

extern "C" { namespace coreimage {

static inline float3 nightRGB(float4 s) {
    return s.a > 1.0e-4 ? s.rgb / s.a : float3(0.0);
}

// 射影変換で位置を合わせる。r0〜r2 は「重ねる先（基準のコマ）の点 → このコマの点」の 3×3 の行列の行
float2 nightWarp(float3 r0, float3 r1, float3 r2, destination dest) {
    float3 p = float3(dest.coord(), 1.0);
    float w = dot(r2, p);
    w = abs(w) < 1.0e-6 ? 1.0e-6 : w;
    return float2(dot(r0, p), dot(r1, p)) / w;
}

// 明るさを gain 倍にする（位置合わせに渡す小さい画を見やすくするだけ。写真には使わない）
float4 nightGain(sample_t s, float gain) {
    return float4(max(s.rgb, float3(0.0)) * gain, s.a);
}

// 明るさの対数（全体の平均を取って、場面の明るさの目安にする）
float4 nightLog(sample_t s) {
    float y = dot(max(s.rgb, float3(0.0)), float3(0.2126, 0.7152, 0.0722));
    float l = log(y + 0.001);
    return float4(l, l, l, 1.0);
}

// 基準のコマとの違い。平方根にしてから比べる（光の粒の揺らぎは明るさの平方根に比例するので、明るい所も暗い所も同じ物差しになる）。
// r＝違い×写っている所、g＝写っている所（位置を合わせて枠の外に出た所は 0）
float4 nightDiff(sample_t ref, sample_t frame) {
    float c = step(0.999, frame.a);
    float3 x = sqrt(max(ref.rgb, float3(0.0)));
    float3 y = sqrt(max(nightRGB(frame), float3(0.0)));
    float3 d = abs(x - y);
    float m = (d.r + d.g + d.b) / 3.0;
    return float4(m * c, c, 0.0, 1.0);
}

// 違いから重みを決める。lo までの違いは揺らぎとして全部重ね、hi を超える所（動いた物）は重ねない
float4 nightWeight(sample_t d, float lo, float hi) {
    float w = 1.0 - smoothstep(lo, hi, d.r);
    return float4(w, w, w, 1.0);
}

// 最初のコマ（基準）。重み 1 で置く。unit は重みの単位（1 ÷ 重ねる最大の枚数。値を 1 以下に収める）
float4 nightStart(sample_t s, float unit) {
    return float4(max(s.rgb, float3(0.0)), 1.0) * unit;
}

// 位置を合わせたコマを足す。枠の外（写っていない所）と、基準と違う所（重み 0）は足さない
float4 nightMerge(sample_t acc, sample_t frame, sample_t weight, float unit) {
    float w = clamp(weight.r, 0.0, 1.0) * step(0.999, frame.a);
    float3 f = max(nightRGB(frame), float3(0.0));
    return acc + float4(f * w, w) * unit;
}

// 仕上げ。重みで割って平均に戻し、暗い所を gain 倍まで持ち上げる。
// いちばん明るい色の成分で曲線を決めるので、色合いは変えず、1 を超えて白く飛ぶ所を作らない（y = g·x ÷ (1 + (g − 1)·x)）
float4 nightTone(sample_t acc, float gain) {
    float3 m = max(nightRGB(acc), float3(0.0));
    float peak = max(m.r, max(m.g, m.b));
    float t = gain * peak / (1.0 + (gain - 1.0) * peak);
    float k = peak > 1.0e-6 ? t / peak : gain;
    return float4(m * k, 1.0);
}

}}

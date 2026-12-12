import SwiftUI
import UIKit

/// Sotto のしるし（サイトの LP の冒頭と同じ形）：インクの粒でできたレンズの二重の輪と「Sotto」の文字。
/// 粒ははじめ横一本の線（しーん）に並び、輪と文字の形に集まる。動きを減らす設定では、集まった後の絵だけを描く。
/// 形と色は site/src/lp.js の冒頭に合わせた（粒の数は端末の負担を考えて少なめ）。
struct BrandMark: View {
    var size: CGFloat = 200

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var start = Date()
    @State private var settled = false

    /// 集まるのにかかる秒数（粒ごとに少しずつずらす分を含む）
    private static let duration: Double = 2.2

    var body: some View {
        Group {
            if reduceMotion || settled {
                canvas(progress: 1)
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSince(start) / Self.duration
                    canvas(progress: min(1, max(0, t)))
                        .onChange(of: t >= 1) { _, done in
                            if done { settled = true }
                        }
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear { start = Date() }
        .accessibilityElement()
        .accessibilityLabel("Sotto")
        .accessibilityAddTraits(.isHeader)
    }

    private func canvas(progress: Double) -> some View {
        let dots = BrandMarkDots.shared
        let dark = scheme == .dark
        return Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let ox = (canvasSize.width - s) / 2, oy = (canvasSize.height - s) / 2
            ctx.blendMode = dark ? .screen : .multiply
            for d in dots.items {
                // 粒ごとに動き出す時刻をずらし、なめらかに止める
                let local = min(1, max(0, (progress * 1.6) - d.seed * 0.6))
                let e = local * local * (3 - 2 * local)
                let x = d.start.x + (d.end.x - d.start.x) * e
                let y = d.start.y + (d.end.y - d.start.y) * e
                let r = d.radius * s
                let rect = CGRect(x: ox + x * s - r, y: oy + y * s - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(dark ? d.ink.dark : d.ink.light))
            }
        }
    }
}

/// 粒の並び。0〜1 の正方形の中の位置で持ち、描くときに大きさを掛ける。一度だけ作って使い回す。
private final class BrandMarkDots {
    struct Ink {
        let light: Color
        let dark: Color
    }

    struct Dot {
        let start: CGPoint
        let end: CGPoint
        let radius: CGFloat
        let seed: Double
        let ink: Ink
    }

    static let shared = BrandMarkDots()

    let items: [Dot]

    /// サイトの冒頭の色に近い 3 色（白い紙では掛け合わせ、暗い画面では明るい色を重ねる）
    private static let inks: [Ink] = [
        Ink(light: Color(red: 0.72, green: 0.34, blue: 0.44).opacity(0.55),
            dark: Color(red: 0.95, green: 0.62, blue: 0.70).opacity(0.55)),
        Ink(light: Color(red: 0.30, green: 0.30, blue: 0.36).opacity(0.55),
            dark: Color(red: 0.85, green: 0.85, blue: 0.92).opacity(0.55)),
        Ink(light: Color(red: 0.86, green: 0.62, blue: 0.68).opacity(0.5),
            dark: Color(red: 0.98, green: 0.80, blue: 0.84).opacity(0.5)),
    ]

    private init() {
        var rng = SplitMix(seed: 7_128)
        var ends: [CGPoint] = []
        var radii: [CGFloat] = []

        // 外の太い輪
        for _ in 0..<1_100 {
            let a = rng.unit() * 2 * .pi
            let r = 0.44 + (rng.unit() - 0.5) * 0.05
            ends.append(CGPoint(x: 0.5 + cos(a) * r, y: 0.5 + sin(a) * r))
            radii.append(0.0045 + rng.unit() * 0.004)
        }
        // 内の細い輪
        for _ in 0..<520 {
            let a = rng.unit() * 2 * .pi
            let r = 0.365 + (rng.unit() - 0.5) * 0.014
            ends.append(CGPoint(x: 0.5 + cos(a) * r, y: 0.5 + sin(a) * r))
            radii.append(0.0035 + rng.unit() * 0.003)
        }
        // 左上の光の弧（レンズの反射）
        for _ in 0..<150 {
            let a = (200 + rng.unit() * 52) * .pi / 180
            let r = 0.32 + (rng.unit() - 0.5) * 0.01
            ends.append(CGPoint(x: 0.5 + cos(a) * r, y: 0.5 + sin(a) * r))
            radii.append(0.003 + rng.unit() * 0.0025)
        }
        // 「Sotto」の文字：一度描いて、塗った画素の上に粒を置く
        let text = Self.textPixels()
        if !text.isEmpty {
            for _ in 0..<1_000 {
                let p = text[Int(rng.unit() * Double(text.count)) % text.count]
                ends.append(CGPoint(x: p.x + (rng.unit() - 0.5) * 0.004, y: p.y + (rng.unit() - 0.5) * 0.004))
                radii.append(0.003 + rng.unit() * 0.003)
            }
        }

        // 始まりは横一本の静かな線（左から右へ並べ、少しだけ揺らす）
        let n = ends.count
        var dots: [Dot] = []
        dots.reserveCapacity(n)
        for i in 0..<n {
            let x = 0.04 + 0.92 * rng.unit()
            let y = 0.5 + (rng.unit() - 0.5) * 0.012
            dots.append(Dot(start: CGPoint(x: x, y: y), end: ends[i], radius: radii[i],
                            seed: rng.unit(), ink: Self.inks[i % Self.inks.count]))
        }
        items = dots
    }

    /// 「Sotto」を明朝（無ければ Georgia）で描き、塗った画素の位置（0〜1）を返す
    private static func textPixels() -> [CGPoint] {
        let w = 240, h = 240
        let font = UIFont(name: "HiraMinProN-W6", size: 50) ?? UIFont(name: "Georgia", size: 50) ?? .systemFont(ofSize: 50)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        let str = NSAttributedString(string: "Sotto", attributes: attrs)
        let bounds = str.boundingRect(with: CGSize(width: w, height: h), options: [.usesLineFragmentOrigin], context: nil)
        var pixels = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return []
        }
        // 白い紙に黒で描く（上下は UIKit の向きに合わせる）
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        str.draw(at: CGPoint(x: (CGFloat(w) - bounds.width) / 2, y: (CGFloat(h) - bounds.height) / 2))
        UIGraphicsPopContext()

        var out: [CGPoint] = []
        for y in stride(from: 0, to: h, by: 2) {
            for x in stride(from: 0, to: w, by: 2) where pixels[y * w + x] < 140 {
                out.append(CGPoint(x: CGFloat(x) / CGFloat(w), y: CGFloat(y) / CGFloat(h)))
            }
        }
        return out
    }
}

/// 毎回同じ形になるよう、種を決めた乱数
private struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 以上 1 未満
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

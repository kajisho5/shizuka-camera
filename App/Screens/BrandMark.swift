import SwiftUI
import UIKit

/// Sotto のしるし（サイトの LP の冒頭と同じ形）：インクの粒でできたレンズの二重の輪と「Sotto」の文字。
/// 粒ははじめ横一本の線（しーん）に並び、輪と文字の形に集まる。動きを減らす設定では、集まった後の絵だけを描く。
/// 粒は近すぎる粒を置かない並べ方で置き、輪と文字の縁がそろって見えるようにした（約 1,900 粒）。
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

    /// 3 色のインク（白い紙では深い赤紫と墨、暗い画面では淡い桃と白）
    private static let inks: [Ink] = [
        Ink(light: Color(red: 92 / 255, green: 52 / 255, blue: 70 / 255).opacity(215 / 255),
            dark: Color(red: 240 / 255, green: 205 / 255, blue: 215 / 255).opacity(220 / 255)),
        Ink(light: Color(red: 150 / 255, green: 70 / 255, blue: 95 / 255).opacity(200 / 255),
            dark: Color(red: 250 / 255, green: 170 / 255, blue: 190 / 255).opacity(210 / 255)),
        Ink(light: Color(red: 60 / 255, green: 58 / 255, blue: 72 / 255).opacity(215 / 255),
            dark: Color(red: 225 / 255, green: 225 / 255, blue: 235 / 255).opacity(220 / 255)),
    ]

    private init() {
        var rng = SplitMix(seed: 7_128)
        var ends: [(CGPoint, CGFloat)] = []

        // 粒は「近すぎる粒を置かない」並べ方（ポアソン円盤）で置き、むらと重なりを無くす
        func ring(_ r0: Double, _ r1: Double, minDist: Double, size: CGFloat) {
            let count = Int(40_000 * (r1 * r1 - r0 * r0) / 0.01)
            var cands: [CGPoint] = []
            cands.reserveCapacity(count)
            for _ in 0..<count {
                let a = rng.unit() * 2 * .pi
                let r = (r0 * r0 + rng.unit() * (r1 * r1 - r0 * r0)).squareRoot()
                cands.append(CGPoint(x: 0.5 + cos(a) * r, y: 0.5 + sin(a) * r))
            }
            for p in Self.spaced(cands, minDist: minDist, rng: &rng) { ends.append((p, size)) }
        }
        ring(0.425, 0.455, minDist: 0.0085, size: 0.0042)   // 外の太い輪
        ring(0.360, 0.368, minDist: 0.0075, size: 0.0034)   // 内の細い輪

        // 左上の光の弧（レンズの反射）
        var arc: [CGPoint] = []
        for _ in 0..<4_000 {
            let a = (198 + rng.unit() * 56) * .pi / 180
            let r = 0.318 + (rng.unit() - 0.5) * 0.006
            arc.append(CGPoint(x: 0.5 + cos(a) * r, y: 0.5 + sin(a) * r))
        }
        for p in Self.spaced(arc, minDist: 0.0075, rng: &rng) { ends.append((p, 0.003)) }

        // 「Sotto」の文字：一度描いて、塗った画素の中に粒を詰める
        var text = Self.textPixels(jitter: &rng)
        for p in Self.spaced(&text, minDist: 0.0056, rng: &rng) { ends.append((p, 0.0033)) }

        // 始まりは横一本の静かな線（左から右へ並べ、少しだけ揺らす）
        var dots: [Dot] = []
        dots.reserveCapacity(ends.count)
        for e in ends {
            let x = 0.04 + 0.92 * rng.unit()
            let y = 0.5 + (rng.unit() - 0.5) * 0.012
            let radius = e.1 * CGFloat(0.85 + 0.3 * rng.unit())
            dots.append(Dot(start: CGPoint(x: x, y: y), end: e.0, radius: radius,
                            seed: rng.unit(), ink: Self.inks[min(Self.inks.count - 1, Int(rng.unit() * Double(Self.inks.count)))]))
        }
        items = dots
    }

    private static func spaced(_ cands: [CGPoint], minDist: Double, rng: inout SplitMix) -> [CGPoint] {
        var c = cands
        return spaced(&c, minDist: minDist, rng: &rng)
    }

    /// 候補を混ぜ、すでに置いた粒から minDist より近い候補を捨てる（格子で近所だけを調べる）
    private static func spaced(_ cands: inout [CGPoint], minDist: Double, rng: inout SplitMix) -> [CGPoint] {
        for i in stride(from: cands.count - 1, to: 0, by: -1) {
            cands.swapAt(i, Int(rng.unit() * Double(i + 1)))
        }
        let cell = minDist / 2.0.squareRoot()
        let n = Int((1 / cell).rounded(.up)) + 1
        var grid = [Int](repeating: -1, count: n * n)
        var out: [CGPoint] = []
        let d2 = minDist * minDist
        for p in cands {
            let gx = Int(p.x / cell), gy = Int(p.y / cell)
            guard gx >= 0, gy >= 0, gx < n, gy < n else { continue }
            var ok = true
            search: for j in max(0, gy - 2)...min(n - 1, gy + 2) {
                for i in max(0, gx - 2)...min(n - 1, gx + 2) {
                    let k = grid[j * n + i]
                    if k >= 0 {
                        let q = out[k]
                        let dx = q.x - p.x, dy = q.y - p.y
                        if dx * dx + dy * dy < d2 { ok = false; break search }
                    }
                }
            }
            if ok {
                grid[gy * n + gx] = out.count
                out.append(p)
            }
        }
        return out
    }

    /// 「Sotto」を明朝（無ければ Georgia）で描き、塗った画素の位置（0〜1、画素の中で少し揺らす）を返す
    private static func textPixels(jitter rng: inout SplitMix) -> [CGPoint] {
        let w = 480, h = 480
        let font = UIFont(name: "HiraMinProN-W6", size: 100) ?? UIFont(name: "Georgia-Bold", size: 100) ?? .systemFont(ofSize: 100, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        let str = NSAttributedString(string: "Sotto", attributes: attrs)
        let bounds = str.boundingRect(with: CGSize(width: w, height: h), options: [.usesLineFragmentOrigin], context: nil)
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                return false
            }
            // 白い紙に黒で描く（上下は UIKit の向きに合わせる）
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            str.draw(at: CGPoint(x: (CGFloat(w) - bounds.width) / 2, y: (CGFloat(h) - bounds.height) / 2))
            UIGraphicsPopContext()
            return true
        }
        guard drawn else { return [] }

        var out: [CGPoint] = []
        for y in 0..<h {
            for x in 0..<w where pixels[y * w + x] < 128 {
                out.append(CGPoint(x: (Double(x) + rng.unit()) / Double(w), y: (Double(y) + rng.unit()) / Double(h)))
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

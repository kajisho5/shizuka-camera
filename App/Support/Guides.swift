import CoreGraphics
import SwiftUI

/// 構図の線（F32。docs/06 §3.4 の 1〜13）。プレビューに重ねるだけで、写真にもビデオにも写さない。
/// 描き方は見本（design/build.py の guide_lines）と同じ。
enum GuideLine: String, CaseIterable, Identifiable {
    case thirds
    case golden
    case cross
    case grid4
    case grid6
    case diagonal
    case diagonal45
    case triangle
    case spiral
    case circle
    case radial
    case symmetry
    case horizon

    var id: String { rawValue }

    var name: String {
        switch self {
        case .thirds: return "三分割"
        case .golden: return "黄金比"
        case .cross: return "中心の十字"
        case .grid4: return "方眼"
        case .grid6: return "細かい方眼"
        case .diagonal: return "対角線"
        case .diagonal45: return "45 度の線"
        case .triangle: return "三角"
        case .spiral: return "らせん"
        case .circle: return "中心の円"
        case .radial: return "放射"
        case .symmetry: return "左右対称"
        case .horizon: return "地平線"
        }
    }

    var detail: String {
        switch self {
        case .thirds: return "縦と横を 3 等分"
        case .golden: return "端から 38.2% と 61.8% に線"
        case .cross: return "真ん中に縦と横の線"
        case .grid4: return "縦と横を 4 等分"
        case .grid6: return "縦と横を 6 等分"
        case .diagonal: return "角から角へ 2 本"
        case .diagonal45: return "4 つの角から 45 度"
        case .triangle: return "対角線と、そこへの垂線"
        case .spiral: return "黄金比の渦。枠の形に合わせて伸ばす"
        case .circle: return "真ん中に円"
        case .radial: return "中心から 30 度ごと"
        case .symmetry: return "真ん中に縦の線 1 本"
        case .horizon: return "3 分の 1 と 3 分の 2 に横の線"
        }
    }

    /// 設定で選べる向きの数（三角は 2、らせんは 4、ほかは 1）
    var turnCount: Int {
        switch self {
        case .triangle: return 2
        case .spiral: return 4
        default: return 1
        }
    }

    /// 向きの名前（読み上げと設定の説明に使う）
    func turnName(_ turn: Int) -> String {
        switch self {
        case .triangle:
            return turn % 2 == 0 ? "左上から右下への対角線" : "右上から左下への対角線"
        case .spiral:
            return ["渦の中心が右下", "渦の中心が左下", "渦の中心が右上", "渦の中心が左上"][turn & 3]
        default:
            return ""
        }
    }

    /// 持ち方（記録の向き）に合わせて回す線。ほかの線は 90 度回しても同じ形か、設定の向きで決める
    var followsHolding: Bool { self == .symmetry || self == .horizon }

    /// rect の中に描く線
    func path(in r: CGRect, turn: Int) -> Path {
        var p = Path()
        func line(_ a: CGPoint, _ b: CGPoint) {
            p.move(to: a)
            p.addLine(to: b)
        }
        func grid(_ fractions: [CGFloat]) {
            for f in fractions {
                line(CGPoint(x: r.minX + r.width * f, y: r.minY), CGPoint(x: r.minX + r.width * f, y: r.maxY))
                line(CGPoint(x: r.minX, y: r.minY + r.height * f), CGPoint(x: r.maxX, y: r.minY + r.height * f))
            }
        }
        let center = CGPoint(x: r.midX, y: r.midY)
        switch self {
        case .thirds:
            grid([1.0 / 3, 2.0 / 3])
        case .golden:
            grid([0.382, 0.618])
        case .grid4:
            grid([0.25, 0.5, 0.75])
        case .grid6:
            grid((1...5).map { CGFloat($0) / 6 })
        case .cross:
            line(CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY))
            line(CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY))
        case .diagonal:
            line(CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
            line(CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY))
        case .diagonal45:
            let starts: [(CGPoint, Double)] = [
                (CGPoint(x: r.minX, y: r.minY), 45), (CGPoint(x: r.maxX, y: r.minY), 135),
                (CGPoint(x: r.minX, y: r.maxY), -45), (CGPoint(x: r.maxX, y: r.maxY), -135),
            ]
            for (o, a) in starts { line(o, Self.ray(in: r, from: o, degrees: a)) }
        case .triangle:
            let (a, b) = turn % 2 == 0
                ? (CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
                : (CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY))
            line(a, b)
            let others = turn % 2 == 0
                ? [CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)]
                : [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)]
            let dx = b.x - a.x, dy = b.y - a.y
            let len2 = dx * dx + dy * dy
            if len2 > 0 {
                for q in others {
                    let t = ((q.x - a.x) * dx + (q.y - a.y) * dy) / len2
                    line(q, CGPoint(x: a.x + dx * t, y: a.y + dy * t))
                }
            }
        case .spiral:
            let pts = Self.spiralPoints(in: r, turn: turn)
            if let first = pts.first {
                p.move(to: first)
                for q in pts.dropFirst() { p.addLine(to: q) }
            }
        case .circle:
            let radius = min(r.width, r.height) * 0.3
            p.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        case .radial:
            for a in stride(from: 0.0, to: 360.0, by: 30.0) { line(center, Self.ray(in: r, from: center, degrees: a)) }
        case .symmetry:
            line(CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY))
        case .horizon:
            line(CGPoint(x: r.minX, y: r.minY + r.height / 3), CGPoint(x: r.maxX, y: r.minY + r.height / 3))
            line(CGPoint(x: r.minX, y: r.minY + r.height * 2 / 3), CGPoint(x: r.maxX, y: r.minY + r.height * 2 / 3))
        }
        return p
    }

    /// o から角度 degrees（画面の座標。右が 0、下回り）の方向へ進み、四角の端に当たる点
    private static func ray(in r: CGRect, from o: CGPoint, degrees: Double) -> CGPoint {
        let dx = CGFloat(cos(degrees * .pi / 180)), dy = CGFloat(sin(degrees * .pi / 180))
        var ts: [CGFloat] = []
        if abs(dx) > 1e-9 { ts += [(r.minX - o.x) / dx, (r.maxX - o.x) / dx] }
        if abs(dy) > 1e-9 { ts += [(r.minY - o.y) / dy, (r.maxY - o.y) / dy] }
        let t = ts.filter { $0 > 1e-6 }.min() ?? 0
        return CGPoint(x: o.x + dx * t, y: o.y + dy * t)
    }

    private static let phi = (1 + sqrt(5.0)) / 2

    /// 黄金比のらせん。黄金長方形で作り、枠の形に合わせて伸ばす（縦長の枠では黄金長方形を立てる）。
    /// turn の 1 の位は左右、2 の位は上下の反転
    static func spiralPoints(in r: CGRect, turn: Int) -> [CGPoint] {
        var rx = 0.0, ry = 0.0, rw = phi, rh = 1.0
        var pts: [(Double, Double)] = []
        for i in 0..<9 {
            let s: Double, c: (Double, Double), a0: Double, a1: Double
            switch i % 4 {
            case 0:
                s = rh; c = (rx + s, ry + s); a0 = 180; a1 = 270; rx += s; rw -= s
            case 1:
                s = rw; c = (rx, ry + s); a0 = 270; a1 = 360; ry += s; rh -= s
            case 2:
                s = rh; c = (rx + rw - s, ry); a0 = 0; a1 = 90; rw -= s
            default:
                s = rw; c = (rx + rw, ry + rh - s); a0 = 90; a1 = 180; rh -= s
            }
            for k in 0...12 {
                let a = (a0 + (a1 - a0) * Double(k) / 12) * .pi / 180
                pts.append((c.0 + s * cos(a), c.1 + s * sin(a)))
            }
        }
        let tall = r.height > r.width
        return pts.map { point in
            var (u, v) = point
            if tall { (u, v) = (v * phi, u / phi) }
            var nu = u / phi, nv = v
            if turn & 1 != 0 { nu = 1 - nu }
            if turn & 2 != 0 { nv = 1 - nv }
            return CGPoint(x: r.minX + CGFloat(nu) * r.width, y: r.minY + CGFloat(nv) * r.height)
        }
    }
}

/// 枠（F32。docs/06 §3.4 の 14〜20）と SNS の目安（F18）。合わせて 1 つだけ選ぶ。
/// 枠は目安で、切り抜かない（切り抜くのは縦横比 F14）。SNS の目安の rawValue は SafeZone と同じ
enum GuideFrame: String, CaseIterable, Identifiable {
    case off
    case square
    case portrait4x5
    case portrait9x16
    case landscape16x9
    case landscape2x1
    case cinema
    case inner
    /// セーフエリア（F34）。大きさ（%）は設定の safeArea
    case safe
    case tiktok
    case shorts
    case reels

    var id: String { rawValue }

    /// 枠の一覧（「なし」を含む 8 行）
    static let shapes: [GuideFrame] = [.off, .square, .portrait4x5, .portrait9x16, .landscape16x9, .landscape2x1, .cinema, .inner, .safe]
    /// SNS の目安（ビデオだけで出す）
    static let social: [GuideFrame] = [.tiktok, .shorts, .reels]

    /// いままでの「SNS の目安を表示」の値から（設定の引き継ぎとロック中の拡張の古い受け渡し）
    init(safeZone: SafeZone) {
        switch safeZone {
        case .off: self = .off
        case .tiktok: self = .tiktok
        case .shorts: self = .shorts
        case .reels: self = .reels
        }
    }

    /// SNS の目安ならその値。枠と「なし」は .off
    var safeZone: SafeZone {
        switch self {
        case .tiktok: return .tiktok
        case .shorts: return .shorts
        case .reels: return .reels
        default: return .off
        }
    }

    var isSocial: Bool { safeZone != .off }

    var name: String {
        switch self {
        case .off: return "なし"
        case .square: return "正方形"
        case .portrait4x5: return "縦長 4:5"
        case .portrait9x16: return "縦長 9:16"
        case .landscape16x9: return "横長 16:9"
        case .landscape2x1: return "横長 2:1"
        case .cinema: return "映画の横長"
        case .inner: return "内側の枠"
        case .safe: return "セーフエリア"
        case .tiktok, .shorts, .reels: return safeZone.name
        }
    }

    var detail: String {
        switch self {
        case .off: return "枠を重ねません"
        case .square: return "1:1"
        case .portrait4x5: return "4:5"
        case .portrait9x16: return "9:16"
        case .landscape16x9: return "16:9"
        case .landscape2x1: return "2:1"
        case .cinema: return "2.39:1"
        case .inner: return "93% と 90% の二重の枠"
        case .safe: return Experimental.naming("点線の枠。大きさは 5〜100%（プロの表示の帯で変える）", "画面の少し内側に点線の枠")
        case .tiktok, .shorts: return "ビデオで、文字やボタンに隠れやすい所（公式の型紙の値）"
        case .reels: return "ビデオで、文字やボタンに隠れやすい所（広く使われている目安）"
        }
    }

    /// 景色に対する 横÷縦。内側の枠・SNS の目安・なしは nil
    var ratio: CGFloat? {
        switch self {
        case .square: return 1
        case .portrait4x5: return 4.0 / 5.0
        case .portrait9x16: return 9.0 / 16.0
        case .landscape16x9: return 16.0 / 9.0
        case .landscape2x1: return 2
        case .cinema: return 2.39
        default: return nil
        }
    }

    /// r（景色の向きの四角）の中の枠。内側の枠は 93% と 90% の 2 つ。映像と同じ形の枠は描かない（空）
    /// セーフエリアは safe（0〜1）の大きさ
    func rects(in r: CGRect, safe: CGFloat = 0.9) -> [CGRect] {
        guard r.width > 0, r.height > 0 else { return [] }
        if self == .inner {
            return [0.93, 0.90].map { f in r.insetBy(dx: r.width * (1 - f) / 2, dy: r.height * (1 - f) / 2) }
        }
        if self == .safe {
            return [r.insetBy(dx: r.width * (1 - safe) / 2, dy: r.height * (1 - safe) / 2)]
        }
        guard let ratio else { return [] }
        if abs(ratio - r.width / r.height) < 0.01 { return [] }
        let size = r.width / r.height > ratio ? CGSize(width: r.height * ratio, height: r.height) : CGSize(width: r.width, height: r.width / ratio)
        return [CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height)]
    }
}

/// 構図の線と枠の色（F34。設定で選ぶ。既定は白）。色そのものが情報なので、色の例外（design-spec §10）
enum GuideColor: String, CaseIterable, Identifiable {
    case white, black, red, green, blue

    var id: String { rawValue }

    var name: String {
        switch self {
        case .white: return "白"
        case .black: return "黒"
        case .red: return "赤"
        case .green: return "緑"
        case .blue: return "青"
        }
    }

    var color: Color {
        switch self {
        case .white: return .white
        case .black: return .black
        case .red: return Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
        case .green: return Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
        case .blue: return Color(red: 0x0A / 255, green: 0x84 / 255, blue: 1)
        }
    }

    /// 線の濃さ（%）の選択肢。既定は 40（F32 の線の 38% に近い値）
    static let opacities = [25, 40, 55, 70, 85, 100]
}

import SwiftUI

/// 構図の線と枠をプレビューに重ねる（F32）。画面の上に描くだけで、写真にもビデオにも写さない。読み上げない。
/// - 線は area（縦横比で切り抜いた枠。無ければプレビュー全体）の内側に描く。
/// - 枠は景色に対して決める。横に持っているあいだ（landscape）は、景色の向きの四角で作って 90 度回す。
///   左右対称・地平線の線も同じく回す。三角・らせんは設定の向きのまま。
struct GuideOverlay: View {
    /// 線（「線を表示」がオフなら nil）
    let line: GuideLine?
    /// 三角・らせんの向き
    let turn: Int
    /// 枠（SNS の目安と「なし」は描かない。SNS の目安は SafeZoneOverlay が描く）
    let frame: GuideFrame
    /// 線を描く範囲。nil はプレビュー全体
    let area: CGRect?
    /// 記録の向きが横か（CameraModel.capturesLandscape）
    let landscape: Bool
    /// 線の色と濃さ（F34。0〜1）
    var color: Color = .white
    var opacity: Double = 0.38
    /// セーフエリアの大きさ（F34。0〜1）
    var safe: CGFloat = 0.9

    var body: some View {
        Canvas { ctx, size in
            let r = area ?? CGRect(origin: .zero, size: size)
            guard r.width > 0, r.height > 0 else { return }
            let scene = landscape ? CGRect(x: r.midX - r.height / 2, y: r.midY - r.width / 2, width: r.height, height: r.width) : r
            let turnToScreen = landscape ? Self.quarterTurn(about: CGPoint(x: r.midX, y: r.midY)) : .identity

            // 枠：外側をごく薄く暗くし（切り抜きの 55% より薄くして、切り抜かないことを見分ける）、1pt・75% の線で囲む
            let rects = frame.rects(in: scene, safe: safe)
            if frame == .inner {
                for (i, f) in rects.enumerated() {
                    let p = Path(f).applying(turnToScreen)
                    ctx.stroke(p, with: .color(color.opacity(0.75)),
                               style: StrokeStyle(lineWidth: 1, dash: i == 0 ? [] : [5, 4]))
                }
            } else if frame == .safe, let f = rects.first {
                // セーフエリア（F34）：構図の線と同じ色と濃さの点線。外側は暗くしない
                ctx.stroke(Path(f).applying(turnToScreen), with: .color(color.opacity(max(opacity, 0.5))),
                           style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            } else if let f = rects.first {
                var outside = Path(CGRect(origin: .zero, size: size))
                outside.addPath(Path(f).applying(turnToScreen))
                ctx.fill(outside, with: .color(.black.opacity(0.32)), style: FillStyle(eoFill: true))
                ctx.stroke(Path(f).applying(turnToScreen), with: .color(color.opacity(0.75)), lineWidth: 1)
            }

            // 線：細い線（見本の 1pt・白・38%。F34 で色と濃さを選べる）
            if let line {
                let p = line.followsHolding ? line.path(in: scene, turn: turn).applying(turnToScreen) : line.path(in: r, turn: turn)
                ctx.stroke(p, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 中心のまわりに 90 度回す（枠と線は上下・左右に対称なので、回す向きはどちらでも同じ形になる）
    private static func quarterTurn(about c: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: c.x, y: c.y).rotated(by: .pi / 2).translatedBy(x: -c.x, y: -c.y)
    }
}

/// 設定（S-12）の行の小さな図：縦長 3:4 の地に、その線か枠を描く
struct GuideIcon: View {
    enum Kind {
        case line(GuideLine, turn: Int)
        case frame(GuideFrame)
    }

    let kind: Kind
    var size: CGFloat = 36

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let iw = s * 0.75, ih = s
            let r = CGRect(x: (canvasSize.width - iw) / 2, y: (canvasSize.height - ih) / 2, width: iw, height: ih)
            let ink = GraphicsContext.Shading.color(.primary)
            ctx.stroke(Path(r), with: .color(.primary.opacity(0.45)), lineWidth: 1)
            switch kind {
            case .line(let line, let turn):
                ctx.stroke(line.path(in: r, turn: turn), with: ink, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            case .frame(let frame):
                if frame == .off {
                    var p = Path()
                    p.move(to: CGPoint(x: r.minX + 3, y: r.maxY - 3))
                    p.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY + 3))
                    ctx.stroke(p, with: .color(.primary.opacity(0.6)), lineWidth: 1.2)
                } else if frame.isSocial {
                    // 隠れやすい所（下の帯と右の列）を塗る
                    ctx.fill(Path(CGRect(x: r.minX, y: r.minY + ih * 0.78, width: iw, height: ih * 0.22)), with: .color(.primary.opacity(0.35)))
                    ctx.fill(Path(CGRect(x: r.minX + iw * 0.8, y: r.minY + ih * 0.3, width: iw * 0.2, height: ih * 0.48)), with: .color(.primary.opacity(0.35)))
                } else {
                    for (i, f) in frame.rects(in: r).enumerated() {
                        ctx.stroke(Path(f), with: ink, style: StrokeStyle(lineWidth: 1.4, dash: i == 0 ? [] : [2, 2]))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.22).fill(Color(uiColor: .tertiarySystemFill)))
        .accessibilityHidden(true)
    }
}

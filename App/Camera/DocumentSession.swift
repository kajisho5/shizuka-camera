import CoreImage
import CoreImage.CIFilterBuiltins
import Observation
import UIKit
import Vision

/// 書類の 1 ページ（補正したあとの画像）
struct DocPage: Identifiable {
    let id = UUID()
    let image: UIImage
    let jpeg: Data
}

/// 書類モード（F7）：検出した四隅を見張って自動で撮り、補正したページをまとめて PDF にする。
@MainActor
@Observable
final class DocumentSession {
    /// いま検出している四隅（無ければ nil）
    private(set) var quad: DocQuad?
    /// 紙が止まっていて、自動撮影を待っているところ
    private(set) var waiting = false
    /// 撮ったページ（撮った順。S-05 で並べ替え・削除できる）
    var pages: [DocPage] = []
    /// 補正中のページ数
    private(set) var processing = 0
    /// いまのページで PDF を作ったか（閉じるときの確認に使う）
    var exported = false

    // 調整用の定数（docs/04 Phase 3：閾値と時間は定数で調整可能に）
    /// 「止まっている」とみなす四隅の動きの上限（画面の割合）
    static let stillThreshold = 0.012
    /// 止まっている時間がこれを超えたら撮る（秒）
    static let stillDuration = 0.9
    /// 撮ったあと、紙がこれ以上動くか見えなくなるまで次を撮らない（同じ紙を何度も撮らない）
    static let rearmDistance = 0.08

    private var stillSince: Date?
    private var lastQuad: DocQuad?
    /// 撮った時の四隅（ここから大きく動くまで次を撮らない）
    private var capturedQuad: DocQuad?
    /// 自動で撮るべき時に呼ぶ
    var onAutoCapture: (() -> Void)?

    /// 検出の結果を受け取る。auto なら、止まったと判定した瞬間に撮る
    func update(_ q: DocQuad?, auto: Bool, canCapture: Bool) {
        quad = q
        guard let q else {
            stillSince = nil
            lastQuad = nil
            waiting = false
            capturedQuad = nil
            return
        }
        if let c = capturedQuad {
            if q.distance(to: c) > Self.rearmDistance { capturedQuad = nil } else {
                waiting = false
                lastQuad = q
                return
            }
        }
        defer { lastQuad = q }
        guard auto, let prev = lastQuad, q.distance(to: prev) < Self.stillThreshold else {
            stillSince = nil
            waiting = false
            return
        }
        let start = stillSince ?? Date()
        stillSince = start
        waiting = true
        if Date().timeIntervalSince(start) >= Self.stillDuration, canCapture {
            stillSince = nil
            waiting = false
            capturedQuad = q
            onAutoCapture?()
        }
    }

    /// 手動で撮ったときも、同じ紙を続けて自動で撮らないようにする
    func markCaptured() {
        capturedQuad = quad
        stillSince = nil
        waiting = false
    }

    func reset() {
        quad = nil
        waiting = false
        stillSince = nil
        lastQuad = nil
        capturedQuad = nil
    }

    /// 撮った写真を補正してページに足す。保存用の JPEG も返す
    func add(photoData: Data, fallback: DocQuad?) async -> DocPage? {
        processing += 1
        defer { processing -= 1 }
        let result = await Task.detached(priority: .userInitiated) { Self.correct(photoData, fallback: fallback) }.value
        guard let result else { return nil }
        let page = DocPage(image: result.0, jpeg: result.1)
        pages.append(page)
        exported = false
        return page
    }

    func clear() {
        pages = []
        exported = false
    }

    /// 紙の四隅で透視補正する。撮った写真で改めて四隅を探し、見つからなければプレビューで見ていた四隅を使う。
    /// どちらも無ければ補正せずにそのまま（手動で紙が見つからないとき）。
    nonisolated static func correct(_ data: Data, fallback: DocQuad?) -> (UIImage, Data)? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let extent = image.extent
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.6
        request.minimumAspectRatio = 0.2
        request.minimumSize = 0.2
        request.quadratureTolerance = 30
        var quad = fallback
        if (try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])) != nil, let o = request.results?.first {
            quad = DocQuad(topLeft: o.topLeft, topRight: o.topRight, bottomRight: o.bottomRight, bottomLeft: o.bottomLeft)
        }
        var output = image
        if let q = quad {
            func px(_ p: CGPoint) -> CGPoint {
                CGPoint(x: extent.minX + p.x * extent.width, y: extent.minY + p.y * extent.height)
            }
            let filter = CIFilter.perspectiveCorrection()
            filter.inputImage = image
            filter.topLeft = px(q.topLeft)
            filter.topRight = px(q.topRight)
            filter.bottomRight = px(q.bottomRight)
            filter.bottomLeft = px(q.bottomLeft)
            if let out = filter.outputImage { output = out }
        }
        let context = CIContext()
        guard let cg = context.createCGImage(output, from: output.extent) else { return nil }
        let ui = UIImage(cgImage: cg)
        guard let jpeg = ui.jpegData(compressionQuality: 0.85) else { return nil }
        return (ui, jpeg)
    }

    /// 撮った順のページを 1 つの PDF にする。幅は A4（595pt）に合わせ、高さは各ページの縦横比のまま
    nonisolated static func makePDF(_ images: [UIImage], name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
        try? FileManager.default.removeItem(at: url)
        let width: CGFloat = 595.2
        let first = images.first.map { CGRect(x: 0, y: 0, width: width, height: width * $0.size.height / max($0.size.width, 1)) }
            ?? CGRect(x: 0, y: 0, width: width, height: 841.8)
        let renderer = UIGraphicsPDFRenderer(bounds: first)
        try renderer.writePDF(to: url) { ctx in
            for img in images {
                let h = width * img.size.height / max(img.size.width, 1)
                let rect = CGRect(x: 0, y: 0, width: width, height: h)
                ctx.beginPage(withBounds: rect, pageInfo: [:])
                img.draw(in: rect)
            }
        }
        return url
    }
}

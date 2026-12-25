import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import ImageIO
import UIKit
import Vision

/// 書類のページの仕上げ（F67）。透視補正のあとに当てる
enum DocFilter: String, CaseIterable, Identifiable, Sendable {
    /// 元の色（補正だけ。F7 のいままでの出力）
    case original
    /// くっきり：影を消して紙を白く、文字を濃くする
    case crisp
    /// グレー
    case gray
    /// 白黒：紙は白、文字は黒の 2 色
    case mono
    /// 写真：色と明るさを自動で整える
    case photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "元の色"
        case .crisp: return "くっきり"
        case .gray: return "グレー"
        case .mono: return "白黒"
        case .photo: return "写真"
        }
    }

    /// VoiceOver で名前のあとに読む説明
    var detail: String {
        switch self {
        case .original: return "補正だけで、色は撮ったまま"
        case .crisp: return "影を消して紙を白く、文字を読みやすく"
        case .gray: return "色を抜いて濃淡だけ"
        case .mono: return "紙は白、文字は黒の 2 色"
        case .photo: return "色と明るさを自動で整える"
        }
    }
}

/// ページの直し（F67）。元の写真から何度でも作り直せるように、元の写真には手を入れずに持つ
struct DocEdit: Equatable, Sendable {
    /// 補正に使う四隅（元の写真の割合。Vision と同じく左下が原点）。nil なら補正しない
    var quad: DocQuad?
    /// 右へ 90° 回した回数（0〜3）
    var turns = 0
    var filter: DocFilter = .original

    /// 写真全体の四隅
    static let whole = DocQuad(topLeft: CGPoint(x: 0, y: 1), topRight: CGPoint(x: 1, y: 1),
                               bottomRight: CGPoint(x: 1, y: 0), bottomLeft: CGPoint(x: 0, y: 0))
}

/// ページの画像を作る（補正 → 回転 → 仕上げ）。どのスレッドからでも呼べる
enum DocRender {
    static let context = CIContext()

    /// 撮ったままの写真（向きを当てたもの）
    static func source(_ data: Data) -> CIImage? {
        CIImage(data: data, options: [.applyOrientationProperty: true])
    }

    /// 編集の画面に出す縮小した元の写真（向きを当てる。縦横比は元と同じなので、四隅の割合はそのまま使える）
    static func proxy(_ data: Data, maxPixel: Int = 1600) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// 撮った写真で紙の四隅を探す（F7 と同じ条件）
    static func detect(_ image: CIImage) -> DocQuad? {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.6
        request.minimumAspectRatio = 0.2
        request.minimumSize = 0.2
        request.quadratureTolerance = 30
        guard (try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])) != nil,
              let o = request.results?.first else { return nil }
        return DocQuad(topLeft: o.topLeft, topRight: o.topRight, bottomRight: o.bottomRight, bottomLeft: o.bottomLeft)
    }

    /// 補正 → 回転 → 仕上げ。原点は (0, 0) にそろえて返す
    static func process(_ image: CIImage, edit: DocEdit) -> CIImage {
        var out = image
        let extent = image.extent
        if let q = edit.quad {
            func px(_ p: CGPoint) -> CGPoint {
                CGPoint(x: extent.minX + p.x * extent.width, y: extent.minY + p.y * extent.height)
            }
            let filter = CIFilter.perspectiveCorrection()
            filter.inputImage = image
            filter.topLeft = px(q.topLeft)
            filter.topRight = px(q.topRight)
            filter.bottomRight = px(q.bottomRight)
            filter.bottomLeft = px(q.bottomLeft)
            if let o = filter.outputImage, !o.extent.isInfinite, o.extent.width >= 1, o.extent.height >= 1 { out = o }
        }
        switch ((edit.turns % 4) + 4) % 4 {
        case 1: out = out.oriented(.right)
        case 2: out = out.oriented(.down)
        case 3: out = out.oriented(.left)
        default: break
        }
        out = out.transformed(by: CGAffineTransform(translationX: -out.extent.minX, y: -out.extent.minY))
        return finish(out, filter: edit.filter)
    }

    /// 仕上げ（F67）。どれも Core Image の標準のフィルタだけで作る
    static func finish(_ image: CIImage, filter: DocFilter) -> CIImage {
        let extent = image.extent
        var out = image
        switch filter {
        case .original:
            return image
        case .crisp:
            out = enhanced(image)
            let c = CIFilter.colorControls()
            c.inputImage = out
            c.contrast = 1.1
            c.saturation = 1.05
            out = c.outputImage ?? out
        case .gray:
            let c = CIFilter.colorControls()
            c.inputImage = image
            c.saturation = 0
            c.contrast = 1.15
            c.brightness = 0.02
            out = c.outputImage ?? out
        case .mono:
            // 影を消して紙を白くしてから 2 色にする（場所ごとの明るさの差を先にならすので、決まった閾値でも紙の明暗に引きずられにくい）
            let c = CIFilter.colorControls()
            c.inputImage = enhanced(image)
            c.saturation = 0
            let t = CIFilter.colorThreshold()
            t.inputImage = c.outputImage
            t.threshold = 0.6
            out = t.outputImage ?? out
        case .photo:
            for f in image.autoAdjustmentFilters(options: [.redEye: false]) {
                f.setValue(out, forKey: kCIInputImageKey)
                out = f.outputImage ?? out
            }
        }
        return out.cropped(to: extent)
    }

    /// 影を消して紙を白く、文字のコントラストを上げる（CIDocumentEnhancer）
    private static func enhanced(_ image: CIImage) -> CIImage {
        let f = CIFilter.documentEnhancer()
        f.inputImage = image
        f.amount = 1
        return f.outputImage?.cropped(to: image.extent) ?? image
    }

    /// 元の写真から、保存と PDF に使う JPEG と一覧の縮小画像を作る
    static func render(_ data: Data, edit: DocEdit) -> (UIImage, Data)? {
        guard let image = source(data) else { return nil }
        let output = process(image, edit: edit)
        guard let cg = context.createCGImage(output, from: output.extent), !OpaqueImage.isBlank(cg),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85),
              let thumb = thumbnail(jpeg) else { return nil }
        return (thumb, jpeg)
    }

    /// 一覧（S-05）と左下の束に出す縮小画像。ページの数だけ展開したまま持つので 400px にする（1 枚約 0.9MB。1200px だと約 8MB。C11）。
    /// 大きな文字で 1 列になると少し柔らかく見えるが、中身を確かめるのは直す画面（1600px の縮小）で行う
    static func thumbnail(_ jpeg: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - 文字を検索できる PDF（F67）

    /// ページの画像から文字を読む（端末の中だけ。通信しない）
    static func recognizeText(_ image: CGImage) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = true
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return [] }
        return request.results ?? []
    }

    /// 読んだ文字を、見えない文字として PDF のページに重ねる（画像の上の同じ場所。検索と選択に使う）。
    /// ctx は UIKit の PDF の文脈（左上が原点、下へ y が増える）。rect はページの画像を描いた場所
    static func drawInvisibleText(_ observations: [VNRecognizedTextObservation], in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)
        for o in observations {
            guard let text = o.topCandidates(1).first?.string, !text.isEmpty else { continue }
            let b = o.boundingBox
            let box = CGRect(x: rect.minX + b.minX * rect.width, y: rect.minY + (1 - b.maxY) * rect.height,
                             width: b.width * rect.width, height: b.height * rect.height)
            guard box.width > 1, box.height > 1 else { continue }
            let font = CTFontCreateWithName("HiraginoSans-W3" as CFString, box.height * 0.8, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
            ]))
            let natural = CTLineGetTypographicBounds(line, nil, nil, nil)
            guard natural > 0 else { continue }
            ctx.saveGState()
            // Core Text は上へ y が増える向きで描くので、行の下端（ベースライン近く）で上下を戻す
            ctx.translateBy(x: box.minX, y: box.maxY - box.height * 0.15)
            ctx.scaleBy(x: box.width / CGFloat(natural), y: -1)
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }
}

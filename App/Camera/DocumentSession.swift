import CoreImage
import CoreLocation
import CoreImage.CIFilterBuiltins
import ImageIO
import Observation
import UIKit
import Vision

/// 書類の 1 ページ（補正したあとの画像）
struct DocPage: Identifiable {
    let id = UUID()
    /// 一覧に出す縮小画像。補正した画像（12MP で約 48MB）をページの数だけ展開したまま持たない
    var image: UIImage
    /// 補正した画像そのもの（写真アプリへの保存と PDF に使う）
    var jpeg: Data
    /// 写真アプリに保存できたか（S-05 の注記に使う）
    var saved = false
    /// 撮ったままの写真（補正の前）。直すときは毎回ここから作り直す（何度直しても画質が落ちない。F67）
    let original: Data
    /// 撮ったときに見つけた四隅（「検出した四隅に戻す」に使う。見つからなければ nil）
    let detected: DocQuad?
    /// いまの直し（四隅・向き・仕上げ）
    var edit: DocEdit
    /// 直すたびに進める。前の直しの仕上げが遅れて届いても、新しい直しを上書きしない
    var revision = 0
    /// 撮ったときの場所（設定で撮影場所を記録しているときだけ）。直したページもこの場所で保存する（A4。無ければ付けない）
    var location: CLLocation?
}

/// 書類モード（F7）：検出した四隅を見張って自動で撮り、補正したページをまとめて PDF にする。
@MainActor
@Observable
final class DocumentSession {
    /// いま検出している四隅（無ければ nil）
    private(set) var quad: DocQuad? {
        didSet { found = quad != nil }
    }
    /// 紙を見つけているか（四隅は細かく動くので、見つけた・見失っただけを見たい画面はこちらを読む）
    private(set) var found = false
    /// App Store のスクリーンショット用の場面（シミュレータだけ。StoreDemo）で、決めた四隅を出す
    func storeDemo(quad: DocQuad) { self.quad = quad }
    /// 紙が止まっていて、自動撮影を待っているところ
    private(set) var waiting = false
    /// 撮ったページ（撮った順。S-05 で並べ替え・削除できる）
    var pages: [DocPage] = []
    /// 撮り始めてからページに足すまでのページ数（撮影中・補正中）。0 でないあいだは PDF を作らない
    private(set) var processing = 0
    /// まとめを閉じる（clear）たびに進める。閉じる前に撮り始めた分を、閉じたあとのまとめに足さない
    private var generation = 0
    /// いまのページで PDF を作ったか（閉じるときの確認に使う）
    var exported = false
    /// 撮り直すページ（F67）。次に撮った 1 枚をこのページと入れ替える
    var retakeID: UUID?
    /// 撮り直しが終わるたびに進める（カメラの画面がまとめを開き直す）
    private(set) var retakeFinished = 0
    /// これから撮るページに当てる仕上げ（「すべてのページに当てる」で変わる。F67）
    var filterForNew: DocFilter = .original
    /// PDF に見えない文字を重ねて、検索・選択できるようにする（F67）
    var searchable = true
    /// 直したページを写真アプリに新しく保存する（CameraModel がつなぐ。保存できたら true）
    var onSaveEdited: ((Data, CLLocation?) async -> Bool)?
    /// ページを直せなかった・保存できなかったときの知らせ（まとめの画面が出す。出したら nil に戻す）
    var problem: String?

    // 調整用の定数（docs/04 Phase 3：閾値と時間は定数で調整可能に）
    /// 「止まっている」とみなす四隅の動きの上限（画面の割合）
    static let stillThreshold = 0.012
    /// 止まっている時間がこれを超えたら撮る（秒）
    static let stillDuration = 0.9
    /// 撮ったあと、紙がこれ以上動くか見えなくなるまで次を撮らない（同じ紙を何度も撮らない）
    static let rearmDistance = 0.08

    /// 紙をこれより長く見失ったら、替えたとみなして次を撮れるようにする（秒）。手が一瞬よぎっただけでは同じ紙を撮り直さない
    static let lostDuration = 0.4

    private var stillSince: Date?
    private var lastQuad: DocQuad?
    /// 紙を見失った時刻（見えているあいだは nil）
    private var lostSince: Date?
    /// 撮った時の四隅（ここから大きく動くまで次を撮らない）
    private var capturedQuad: DocQuad?
    /// 自動で撮るべき時に呼ぶ
    var onAutoCapture: (() -> Void)?

    /// 検出の結果を受け取る。auto なら、止まったと判定した瞬間に撮る。
    /// 見つからない（nil）は、見失ったときに 1 回だけ届く
    func update(_ q: DocQuad?, auto: Bool, canCapture: Bool) {
        if quad != q { quad = q }
        guard let q else {
            stillSince = nil
            lastQuad = nil
            waiting = false
            if lostSince == nil { lostSince = Date() }
            return
        }
        if let lost = lostSince {
            if Date().timeIntervalSince(lost) >= Self.lostDuration { capturedQuad = nil }
            lostSince = nil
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
        lostSince = nil
    }

    /// 撮り始めた 1 枚。押したときのまとめと、撮り直すページを覚えておく
    /// （仕上げのあいだに閉じた・撮り直しを始めた・やめたときに、別のページと入れ替えないため）
    struct Shot {
        fileprivate let generation: Int
        fileprivate let retake: UUID?
    }

    /// 撮り直しの 1 枚を撮っているところ。終わるまで次を撮らない（2 枚目が余分なページにならないように）
    private(set) var retaking = false

    /// シャッターを押したときに呼ぶ。返したものを add か cancelShot に渡す
    func beginShot() -> Shot {
        processing += 1
        if retakeID != nil { retaking = true }
        return Shot(generation: generation, retake: retakeID)
    }

    /// 撮れなかったとき
    func cancelShot(_ shot: Shot) {
        end(shot)
    }

    private func end(_ shot: Shot) {
        processing -= 1
        if shot.retake != nil { retaking = false }
    }

    /// 撮った写真を補正してページに足す。保存用の JPEG も返す。
    /// 撮っているあいだにまとめを閉じていたら、ページには足さずに返す（写真アプリには保存する。S-05 の「破棄」の説明どおり）
    /// 撮り直しのとき（shot.retake）は、そのページと入れ替える（F67）。途中で撮り直しをやめていたら、ふつうのページとして足す
    func add(photoData: Data, fallback: DocQuad?, shot: Shot, location: CLLocation? = nil) async -> DocPage? {
        defer { end(shot) }
        let filter = filterForNew
        let result = await Task.detached(priority: .userInitiated) { Self.correct(photoData, fallback: fallback, filter: filter) }.value
        guard let result else { return nil }
        var page = DocPage(image: result.image, jpeg: result.jpeg, original: photoData, detected: result.detected,
                           edit: result.edit)
        page.location = location
        if shot.generation == generation {
            if let target = shot.retake, target == retakeID, let i = pages.firstIndex(where: { $0.id == target }) {
                pages[i] = page
                retakeID = nil
                retakeFinished += 1
            } else {
                pages.append(page)
            }
            exported = false
        }
        return page
    }

    /// 撮り直しをやめる
    func cancelRetake() {
        retakeID = nil
    }

    /// ページの直しを当てる（F67）。元の写真から作り直し、写真アプリには新しい 1 枚として保存する（撮ったときの写真は消さない）
    func apply(_ edit: DocEdit, to id: UUID) async {
        guard let i = pages.firstIndex(where: { $0.id == id }), pages[i].edit != edit else { return }
        let previous = (pages[i].edit, pages[i].saved)
        pages[i].edit = edit
        pages[i].revision += 1
        pages[i].saved = false
        let revision = pages[i].revision
        let original = pages[i].original
        let location = pages[i].location
        exported = false
        processing += 1
        defer { processing -= 1 }
        let result = await Task.detached(priority: .userInitiated) { DocRender.render(original, edit: edit) }.value
        guard let j = pages.firstIndex(where: { $0.id == id }), pages[j].revision == revision else { return }
        guard let result else {
            // 作り直せなかった：直す前のままに戻して知らせる（黙って直したことにしない）
            AppLog.note("書類のページを作り直せなかった")
            pages[j].edit = previous.0
            pages[j].saved = previous.1
            problem = "ページを直せませんでした。もう一度試してください。"
            return
        }
        pages[j].image = result.0
        pages[j].jpeg = result.1
        if await onSaveEdited?(result.1, location) == true, let k = pages.firstIndex(where: { $0.id == id }), pages[k].revision == revision {
            pages[k].saved = true
        }
    }

    /// 同じ仕上げをすべてのページと、これから撮るページに当てる（F67）。except は当てないページ（撮り直すページ）
    func applyFilterToAll(_ filter: DocFilter, except: UUID? = nil) async {
        filterForNew = filter
        for id in pages.map(\.id) where id != except {
            guard let page = pages.first(where: { $0.id == id }), page.edit.filter != filter else { continue }
            var edit = page.edit
            edit.filter = filter
            await apply(edit, to: id)
        }
    }

    /// ページを消す（まとめから外すだけ。写真アプリの写真は消さない）
    func remove(_ id: UUID) {
        pages.removeAll { $0.id == id }
        if retakeID == id { retakeID = nil }
        exported = false
    }

    /// 写真アプリに保存できたページに印を付ける
    func markSaved(_ id: UUID) {
        if let i = pages.firstIndex(where: { $0.id == id }) { pages[i].saved = true }
    }

    func clear() {
        pages = []
        exported = false
        retakeID = nil
        generation += 1
    }

    struct Corrected {
        let image: UIImage
        let jpeg: Data
        let detected: DocQuad?
        let edit: DocEdit
    }

    /// 紙の四隅で透視補正する。撮った写真で改めて四隅を探し、見つからなければプレビューで見ていた四隅を使う。
    /// どちらも無ければ補正せずにそのまま（手動で紙が見つからないとき）。直すとき（F67）は元の写真から DocRender.render で作り直す
    nonisolated static func correct(_ data: Data, fallback: DocQuad?, filter: DocFilter = .original) -> Corrected? {
        guard let image = DocRender.source(data) else { return nil }
        let quad = DocRender.detect(image) ?? fallback
        let edit = DocEdit(quad: quad, turns: 0, filter: filter)
        let output = DocRender.process(image, edit: edit)
        guard let cg = DocRender.context.createCGImage(output, from: output.extent), !OpaqueImage.isBlank(cg) else { return nil }
        guard let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85), let thumb = DocRender.thumbnail(jpeg) else { return nil }
        return Corrected(image: thumb, jpeg: jpeg, detected: quad, edit: edit)
    }

    enum PDFError: Error { case unreadablePage }

    /// 撮った順のページを 1 つの PDF にする。幅は A4（595pt）に合わせ、高さは各ページの縦横比のまま。
    /// ページは保存した JPEG から 1 枚ずつ読む（全ページを同時に展開しない）。
    /// searchable なら、各ページで文字を読んで見えない文字として重ねる（検索・選択できる PDF。F67）
    nonisolated static func makePDF(_ pages: [Data], name: String, searchable: Bool = false) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
        try? FileManager.default.removeItem(at: url)
        let width: CGFloat = 595.2
        func image(_ jpeg: Data) throws -> CGImage {
            guard let provider = CGDataProvider(data: jpeg as CFData),
                  let cg = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                throw PDFError.unreadablePage
            }
            return cg
        }
        func height(_ cg: CGImage) -> CGFloat { width * CGFloat(cg.height) / CGFloat(max(cg.width, 1)) }
        let first = try pages.first.map { CGRect(x: 0, y: 0, width: width, height: height(try image($0))) }
            ?? CGRect(x: 0, y: 0, width: width, height: 841.8)
        let renderer = UIGraphicsPDFRenderer(bounds: first)
        var failure: Error?
        try renderer.writePDF(to: url) { ctx in
            for jpeg in pages where failure == nil {
                autoreleasepool {
                    do {
                        let cg = try image(jpeg)
                        let rect = CGRect(x: 0, y: 0, width: width, height: height(cg))
                        ctx.beginPage(withBounds: rect, pageInfo: [:])
                        UIImage(cgImage: cg).draw(in: rect)
                        if searchable {
                            DocRender.drawInvisibleText(DocRender.recognizeText(cg), in: rect, context: ctx.cgContext)
                        }
                    } catch {
                        failure = error
                    }
                }
            }
        }
        if let failure {
            try? FileManager.default.removeItem(at: url)
            throw failure
        }
        return url
    }
}

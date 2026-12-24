import AVFoundation
import CoreImage
import Foundation
import Metal
import Vision

/// ベストショット（F44）の結果
enum BestShotResult {
    /// 保存用の HEIF。candidates は比べたコマの数、faces は顔の写りで比べたか
    case done(CapturedPhoto, candidates: Int, faces: Bool)
    case failure(String)
}

/// ベストショット（F44）。オンのあいだ、プレビューと同じ流れのコマを AVCaptureVideoDataOutput で受け取り、
/// 直近の約 1 秒を間引いて手元に写しておく。シャッターを押したら、そのあと約 0.5 秒も集め、
/// ぶれの少なさ（ラプラシアンの分散）と、顔があれば Vision の顔の写りの良さ（目を閉じていない・正面など）で比べて、いちばん良い 1 枚を HEIF にする。
/// 写真の出力（AVCapturePhotoOutput）は使わないので、シャッターの音の経路を通らない。
///
/// メモリ：カメラのバッファは持たない（受け取ったらすぐ自分のプールのバッファに写して返す）。
/// 写したバッファは押す前は 3 コマ／秒、押したあとは 6 コマ／秒に間引き、押す前 1 秒・押したあと 0.5 秒（12MP の 4:2:0 で 1 枚約 18MB）まで。
/// プールに上限を付け、上限に当たったコマは写さない
final class BestShotPicker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 押す前に残しておく秒数
    static let before = 1.0
    /// 押したあとに集める秒数
    static let after = 0.5
    /// 手元に写す間隔（秒）。まばたき（0.1〜0.3 秒）を外せる細かさで、メモリに収まる数
    static let interval = 1.0 / 6
    /// 押す前（待っているあいだ）に写す間隔（秒）。待っているあいだはずっと 12MP を写し続けるので、間を空けて電池と熱を抑える（C2）。
    /// 押したあとは interval で細かく集める
    static let idleInterval = 1.0 / 3
    /// 写しておく最大の枚数（押す前・押したあと・計算中の 1 枚の余裕）
    static let maxBuffers = Int((before + after) / interval) + 2
    /// 保存の長い辺の上限（12MP 以下）
    static let maxLongSide = 4032
    /// 顔の写りを測るときの長い辺（12MP のまま Vision に渡すと重い。C14）
    static let faceLongSide: CGFloat = 1280
    /// 押してから、集め終わらなくても選ぶ（コマが届かなくなっても待ち続けない）までの秒数（C7）
    static let timeout = after + 1

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.bestshot", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// 作るのが重いので、初めて使うときに作る（起動のときに、使わない機能の分まで作らない）
    private static let sharedContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: [.cacheIntermediates: false]) }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private var context: CIContext { Self.sharedContext }
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    /// 写しておいたコマ（queue の上だけで触る）
    private struct Kept {
        let buffer: CVPixelBuffer
        /// コマの時刻（秒。カメラの時計）
        let time: Double
        let sharpness: Double
    }
    private var ring: [Kept] = []
    private var lastKept = -Double.infinity
    /// いちばん新しく届いたコマの時刻（押した時刻として使う。カメラの時計で比べるため）
    private var lastSeen: Double?
    private var pool: CVPixelBufferPool?
    private var poolFormat: OSType = 0
    private var poolWidth = 0, poolHeight = 0

    /// シャッターを押したあと、集め終わるのを待っている
    private struct Pending {
        let id: Int
        let shutter: Double
        let finished: (BestShotResult) -> Void
    }
    private var nextPendingID = 0
    private var pending: Pending?
    /// 比べて書き出している（そのあいだはコマを写さない）
    private var busy = false

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 元の大きさのコマを受け取る（夜と同じ。自動のままだと画面の大きさに縮めて届くことがある）
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// 出力をセッションにつないだあと（組み直しの中）で呼ぶ。受け取る形式を 8bit の 4:2:0 にする（ぶれの計算は明るさの面だけを読む）
    func configureFormat() {
        let available = output.availableVideoPixelFormatTypes
        if let t = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange].first(where: available.contains) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: t]
        }
    }

    /// 写しておいたコマを捨てる（向き・カメラが変わったとき。前の向きのコマを選ばないように）
    func reset() {
        queue.async {
            self.ring.removeAll()
            self.lastKept = -Double.infinity
            // 前のコマの時刻を押した時刻にしない（C7）
            self.lastSeen = nil
        }
    }

    /// カメラが止まる・組み直されるとき：押したあとなら、写してあるコマから選んで終える（撮った分を黙って捨てない）。
    /// 1 枚も無ければやめて、理由を伝える。because は理由（「カメラが止まった」など）
    func finish(because: String) {
        queue.async {
            if let p = self.pending { self.settle(p, empty: "\(because)ので、ベストショットをやめました") }
            self.ring.removeAll()
            self.lastKept = -Double.infinity
            self.lastSeen = nil
        }
    }

    /// 押したあとの 1 回を、いま写してあるコマから選んで終える。1 枚も無ければ empty の文を返す
    private func settle(_ p: Pending, empty: String) {
        pending = nil
        let candidates = ring.filter { $0.time >= p.shutter - Self.before }
        ring.removeAll()
        lastKept = -Double.infinity
        guard !candidates.isEmpty else {
            p.finished(.failure(empty))
            return
        }
        busy = true
        let result = pick(candidates, shutter: p.shutter)
        busy = false
        p.finished(result)
    }

    /// シャッター。押した時点の前後のコマから選ぶ。finished は queue の上で呼ぶ
    func capture(finished: @escaping (BestShotResult) -> Void) {
        queue.async {
            guard self.pending == nil, !self.busy else {
                finished(.failure("ベストショットを選んでいるところです"))
                return
            }
            guard let now = self.lastSeen else {
                finished(.failure("準備中です。もう一度お試しください"))
                return
            }
            let id = self.nextPendingID
            self.nextPendingID &+= 1
            self.pending = Pending(id: id, shutter: now, finished: finished)
            // コマが届かなくなった（止まった・組み直した）ときも、選び終えるか失敗にして、ベストショットが「選んでいる」のまま残らないようにする（C7）
            self.queue.asyncAfter(deadline: .now() + Self.timeout) {
                guard let p = self.pending, p.id == id else { return }
                self.settle(p, empty: "映像が途切れたため、ベストショットを中止しました")
            }
        }
    }

    // MARK: - コマを受け取る

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !busy, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite else { return }
        lastSeen = time
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        if let first = ring.first, CVPixelBufferGetWidth(first.buffer) != w || CVPixelBufferGetHeight(first.buffer) != h {
            // 大きさ・向きが変わった（組み直し・持ち替え）。前のコマは比べない
            ring.removeAll()
        }
        if time - lastKept >= (pending == nil ? Self.idleInterval : Self.interval) * 0.9 {
            // 古いコマから手放す（プールに返して、次の写しに使う）
            let keepFrom = pending.map { $0.shutter - Self.before } ?? time - Self.before
            ring.removeAll { $0.time < keepFrom }
            if let copy = copyFrame(pb) {
                ring.append(Kept(buffer: copy.buffer, time: time, sharpness: copy.sharpness))
                lastKept = time
            }
        }
        if let p = pending, time >= p.shutter + Self.after {
            pending = nil
            let candidates = ring.filter { $0.time >= p.shutter - Self.before }
            ring.removeAll()
            lastKept = -Double.infinity
            busy = true
            // 比べて書き出すのは次の順番で（このメソッドを抜けてカメラのバッファを返してから）
            queue.async { [weak self] in
                guard let self else { return }
                let result = self.pick(candidates, shutter: p.shutter)
                self.busy = false
                p.finished(result)
            }
        }
    }

    /// 受け取ったコマを自分のバッファに写し、写すついでに明るさの面からぶれの少なさを測る。
    /// プールの上限に当たったら nil（そのコマは写さない）
    private func copyFrame(_ src: CVPixelBuffer) -> (buffer: CVPixelBuffer, sharpness: Double)? {
        let format = CVPixelBufferGetPixelFormatType(src)
        let w = CVPixelBufferGetWidth(src), h = CVPixelBufferGetHeight(src)
        guard CVPixelBufferIsPlanar(src), CVPixelBufferGetPlaneCount(src) == 2 else { return nil }
        if pool == nil || poolFormat != format || poolWidth != w || poolHeight != h {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: format,
                kCVPixelBufferWidthKey as String: w,
                kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else { return nil }
            pool = p
            poolFormat = format
            poolWidth = w
            poolHeight = h
        }
        guard let pool else { return nil }
        // 上限を超えて作らない（kCVReturnWouldExceedAllocationThreshold が返る）
        let aux = [kCVPixelBufferPoolAllocationThresholdKey as String: Self.maxBuffers] as CFDictionary
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, aux, &out) == kCVReturnSuccess, let dst = out else { return nil }
        guard CVPixelBufferLockBaseAddress(src, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly) }
        guard CVPixelBufferLockBaseAddress(dst, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(dst, []) }
        for i in 0..<2 {
            guard let s = CVPixelBufferGetBaseAddressOfPlane(src, i), let d = CVPixelBufferGetBaseAddressOfPlane(dst, i) else { return nil }
            let sRow = CVPixelBufferGetBytesPerRowOfPlane(src, i), dRow = CVPixelBufferGetBytesPerRowOfPlane(dst, i)
            let rows = CVPixelBufferGetHeightOfPlane(src, i)
            if sRow == dRow {
                memcpy(d, s, sRow * rows)
            } else {
                let n = min(sRow, dRow)
                for y in 0..<rows { memcpy(d + y * dRow, s + y * sRow, n) }
            }
        }
        CVBufferPropagateAttachments(src, dst)
        guard let y = CVPixelBufferGetBaseAddressOfPlane(dst, 0) else { return nil }
        let sharpness = Self.sharpness(y.assumingMemoryBound(to: UInt8.self), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(dst, 0),
                                       width: CVPixelBufferGetWidthOfPlane(dst, 0), height: CVPixelBufferGetHeightOfPlane(dst, 0))
        return (dst, sharpness)
    }

    /// ぶれ・ピンぼけの少なさ：明るさの面の中央 60% を 2 画素おきに見て、ラプラシアン（上下左右との差）の分散。
    /// 同じ場面のコマどうしで比べるだけなので、値の大きさそのものに意味は無い
    static func sharpness(_ y: UnsafePointer<UInt8>, rowBytes: Int, width: Int, height: Int) -> Double {
        let step = 2
        let x0 = width / 5, x1 = width - width / 5
        let y0 = height / 5, y1 = height - height / 5
        guard x1 - x0 > step * 4, y1 - y0 > step * 4 else { return 0 }
        var sum = 0.0, sum2 = 0.0, n = 0.0
        var row = y0 + step
        while row < y1 - step {
            let up = y + (row - step) * rowBytes, mid = y + row * rowBytes, down = y + (row + step) * rowBytes
            var col = x0 + step
            while col < x1 - step {
                let c = Int(mid[col]) * 4
                let lap = Double(c - Int(mid[col - step]) - Int(mid[col + step]) - Int(up[col]) - Int(down[col]))
                sum += lap
                sum2 += lap * lap
                n += 1
                col += step
            }
            row += step
        }
        guard n > 0 else { return 0 }
        let mean = sum / n
        return sum2 / n - mean * mean
    }

    // MARK: - 選ぶ

    private struct Scored {
        let kept: Kept
        var faceQuality: Double?
    }

    /// いちばん良いコマを選んで HEIF にする
    private func pick(_ candidates: [Kept], shutter: Double) -> BestShotResult {
        guard !candidates.isEmpty else { return .failure("撮影できませんでした。もう一度お試しください") }
        // 顔の写りの良さ（VNDetectFaceCaptureQualityRequest。iOS 13〜。0〜1 で、同じ人のコマどうしを比べるための値と Apple の説明）
        // https://developer.apple.com/documentation/vision/vndetectfacecapturequalityrequest
        var scored = candidates.map { Scored(kept: $0, faceQuality: nil) }
        for i in scored.indices {
            scored[i].faceQuality = faceQuality(scored[i].kept.buffer)
        }
        let anyFaces = scored.contains { $0.faceQuality != nil }
        let maxSharp = max(scored.map(\.kept.sharpness).max() ?? 0, 1e-6)
        func total(_ s: Scored) -> Double {
            let sharp = s.kept.sharpness / maxSharp
            // 押した瞬間から離れたコマを少しだけ下げる（同じくらい良ければ、押したときに近いほう）
            let nearness = -0.05 * abs(s.kept.time - shutter)
            guard anyFaces else { return sharp + nearness }
            // 顔が写っているコマがあれば、顔の写りを重く見る（顔が無いコマは顔の点が 0）
            return 0.6 * (s.faceQuality ?? 0) + 0.4 * sharp + nearness
        }
        guard let best = scored.max(by: { total($0) < total($1) }) else { return .failure("撮影できませんでした。もう一度お試しください") }
        var image = CIImage(cvPixelBuffer: best.kept.buffer)
        let long = max(image.extent.width, image.extent.height)
        if long > CGFloat(Self.maxLongSide) {
            guard let scaled = LookRender.scaled(image, by: Double(CGFloat(Self.maxLongSide) / long)) else { return .failure("撮影できませんでした。もう一度お試しください") }
            image = scaled
        }
        let rect = image.extent.integral
        // アルファの面を持たない画像で書く（A10）
        guard let cg = OpaqueImage.cgImage(image, from: rect, context: context, colorSpace: Self.displayP3) else {
            return .failure("写真を保存できませんでした。もう一度お試しください")
        }
        guard let data = NightStacker.heif(cg) else { return .failure("写真を保存できませんでした。もう一度お試しください") }
        return .done(CapturedPhoto(data: data, isProxy: false), candidates: candidates.count, faces: anyFaces)
    }

    /// 顔の写りの良さの平均（顔が無い・測れなければ nil）。コマは記録の向きで立っている
    /// 12MP のまま渡すと重いので、長い辺 1280 に縮めた画で測る（C14）
    private func faceQuality(_ buffer: CVPixelBuffer) -> Double? {
        let request = VNDetectFaceCaptureQualityRequest()
        var image = CIImage(cvPixelBuffer: buffer)
        let long = max(image.extent.width, image.extent.height)
        if long > Self.faceLongSide, let scaled = LookRender.scaled(image, by: Double(Self.faceLongSide / long)) {
            image = scaled
        }
        let handler = VNImageRequestHandler(ciImage: image, orientation: .up, options: [.ciContext: context])
        do {
            try handler.perform([request])
        } catch {
            // 測れなかったコマは顔の点なしで比べる（ぶれの少なさだけ）
            return nil
        }
        let values = (request.results ?? []).compactMap { $0.faceCaptureQuality }.map(Double.init)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

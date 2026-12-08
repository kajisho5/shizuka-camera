import AVFoundation
import AudioToolbox
import CoreImage
import ImageIO
import Photos
import SwiftUI
import UIKit

/// 利用者に「音が鳴ったか」を聞くための質問。端末から音の有無は測れないので、人が答える。
struct SoundQuestion: Identifiable {
    let id = UUID()
    let text: String
}

/// 実験の本体。カメラの構成・撮影・録画・結果ログをまとめて持つ。
/// セッションの操作は sessionQueue、画面に出す値の更新はメインスレッドで行う。
final class Lab: NSObject, ObservableObject {
    // 画面に出すもの
    @Published var logLines: [String] = []
    @Published var questions: [SoundQuestion] = []
    @Published var busy = false
    @Published var simState = "SIMあり"
    @Published var silentState = "マナーモード オフ"
    @Published var note = ""

    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "spike.session")
    let frameQueue = DispatchQueue(label: "spike.frames")
    let ciContext = CIContext()

    // 今の構成
    var device: AVCaptureDevice?
    let photoOutput = AVCapturePhotoOutput()
    let videoDataOutput = AVCaptureVideoDataOutput()
    let movieOutput = AVCaptureMovieFileOutput()

    // 撮影中の状態
    var photoLabel = ""
    /// T5: 撮影直前にシステムのシャッター音（ID 1108）を破棄する。公開資料に載っていない挙動を試すためのもの
    var disposeShutterSound = false
    var movieLabel = "T4a"
    var liveMode = false
    var livePhotoData: Data?
    var liveMovieURL: URL?
    var burstLeft = 0
    var wantFrame = false
    var frameLabel = ""
    var writer: AVAssetWriter?
    var writerInput: AVAssetWriterInput?
    var writerStarted = false
    var writerURL: URL?
    var writerLabel = ""

    // MARK: - ログ

    var logText: String { logLines.joined(separator: "\n") }

    /// ログはファイルにも 1 行ずつ書き足す（アプリが落ちても次の起動で読み戻せるように）
    static let logURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("spike-log.txt")
    private static let fileLock = NSLock()

    static func appendToFile(_ line: String) {
        fileLock.lock()
        defer { fileLock.unlock() }
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: logURL) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.synchronize()
            try? h.close()
        } else {
            try? data.write(to: logURL)
        }
    }

    func log(_ s: String) {
        Self.appendToFile(s)
        DispatchQueue.main.async { self.logLines.append(s) }
    }

    /// 保存したログを消して、画面のログも空にする
    func clearLog() {
        Self.fileLock.lock()
        try? FileManager.default.removeItem(at: Self.logURL)
        Self.fileLock.unlock()
        logLines.removeAll()
        envInfo()
    }

    func ask(_ text: String) {
        DispatchQueue.main.async { self.questions.append(SoundQuestion(text: text)) }
    }

    func answer(_ q: SoundQuestion, rang: Bool) {
        let line = "  音: \(q.text) → \(rang ? "鳴った" : "鳴らなかった")"
        Self.appendToFile(line)
        logLines.append(line)
        questions.removeAll { $0.id == q.id }
    }

    func setBusy(_ b: Bool) {
        if !b { UserDefaults.standard.removeObject(forKey: "spike.lastStep") }
        DispatchQueue.main.async { self.busy = b }
    }

    /// 落ちたときに原因の手順が分かるよう、手順を始める前に端末へ書き残す（次の起動でログに出す）
    func step(_ s: String) {
        UserDefaults.standard.set(s, forKey: "spike.lastStep")
        UserDefaults.standard.synchronize()
        log("  → \(s)")
    }

    /// 撮影ごとに条件を残す（地域・SIM・マナーモード・音量）。
    func header(_ title: String) {
        let vol = AVAudioSession.sharedInstance().outputVolume
        let region = Locale.current.region?.identifier ?? "?"
        DispatchQueue.main.async {
            var line = "■ \(title)  [地域 \(region) / \(self.simState) / \(self.silentState) / 音量 \(Int(vol * 100))%"
            if !self.note.isEmpty { line += " / \(self.note)" }
            line += "]"
            Self.appendToFile(line)
            self.logLines.append(line)
        }
    }

    // MARK: - 権限

    func start() {
        if let saved = try? String(contentsOf: Self.logURL, encoding: .utf8), !saved.isEmpty {
            logLines = saved.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
        }
        if let last = UserDefaults.standard.string(forKey: "spike.lastStep") {
            log("！前回はこの手順の途中でアプリが落ちました: \(last)")
            UserDefaults.standard.removeObject(forKey: "spike.lastStep")
        }
        AVCaptureDevice.requestAccess(for: .video) { ok in
            if !ok { self.log("カメラの許可がありません（設定アプリ → しずかカメラ → カメラ）") }
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            if status != .authorized && status != .limited {
                self.log("写真への保存の許可がありません（寸法は保存なしでも記録します）")
            }
        }
        envInfo()
        sessionQueue.async {
            self.configureWide(photo: true)
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    // MARK: - T0 端末情報

    func envInfo() {
        var sys = utsname()
        uname(&sys)
        let model = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        log("端末 \(model) / iOS \(UIDevice.current.systemVersion) / 地域 \(Locale.current.region?.identifier ?? "?") / 言語 \(Locale.preferredLanguages.first ?? "?") / 時間帯 \(TimeZone.current.identifier)")
    }

    // MARK: - 構成

    func backDevice(_ type: AVCaptureDevice.DeviceType) -> AVCaptureDevice? {
        AVCaptureDevice.default(type, for: .video, position: .back)
    }

    /// 入出力を入れ替える。sessionQueue の上で呼ぶ。
    func rebuild(device dev: AVCaptureDevice, outputs: [AVCaptureOutput]) -> Bool {
        // T7a で入れた Live Photos を戻す（構成によっては使えず、撮影時に落ちるため）
        if photoOutput.isLivePhotoCaptureEnabled { photoOutput.isLivePhotoCaptureEnabled = false }
        session.beginConfiguration()
        for i in session.inputs { session.removeInput(i) }
        for o in session.outputs { session.removeOutput(o) }
        session.sessionPreset = .inputPriority
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
            session.commitConfiguration()
            log("  カメラを入れられませんでした: \(dev.localizedName)")
            return false
        }
        session.addInput(input)
        for o in outputs {
            if session.canAddOutput(o) { session.addOutput(o) } else { log("  出力を追加できませんでした: \(type(of: o))") }
        }
        session.commitConfiguration()
        device = dev
        return true
    }

    /// 写真の既定構成（メインのカメラ、写真向けの標準フォーマット）。
    func configureWide(photo: Bool) {
        guard let dev = backDevice(.builtInWideAngleCamera) else { log("メインのカメラが見つかりません"); return }
        if photoOutput.isLivePhotoCaptureEnabled { photoOutput.isLivePhotoCaptureEnabled = false }
        session.beginConfiguration()
        for i in session.inputs { session.removeInput(i) }
        for o in session.outputs { session.removeOutput(o) }
        session.sessionPreset = .photo
        session.automaticallyConfiguresCaptureDeviceForWideColor = true
        if let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        session.commitConfiguration()
        device = dev
        photoOutput.maxPhotoQualityPrioritization = .quality
        if photoOutput.isAppleProRAWSupported { photoOutput.isAppleProRAWEnabled = false }
    }

    // MARK: - T1 写真の音（標準 / 抑制フラグ）

    func testPhotoDefault(suppress: Bool) {
        setBusy(true)
        sessionQueue.async {
            self.disposeShutterSound = false
            self.configureWide(photo: true)
            if !self.session.isRunning { self.session.startRunning() }
            let supported = self.photoOutput.isShutterSoundSuppressionSupported
            self.header(suppress ? "T1b 写真（音を消す指定あり）" : "T1a 写真（標準）")
            self.log("  isShutterSoundSuppressionSupported = \(supported)")
            let settings = AVCapturePhotoSettings()
            if suppress {
                if supported {
                    settings.isShutterSoundSuppressionEnabled = true
                } else {
                    self.log("  この端末・地域では音を消す指定ができないため、指定なしで撮ります")
                }
            }
            self.capturePhoto(settings, label: suppress ? "T1b" : "T1a")
        }
    }

    // MARK: - T2 フォーマット一覧と、動画フレームを静止画として保存

    func listFormats() {
        setBusy(true)
        sessionQueue.async {
            self.header("T2a フォーマット一覧（背面）")
            let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .builtInTripleCamera]
            for t in types {
                guard let dev = self.backDevice(t) else { self.log("  \(t.rawValue): なし"); continue }
                self.log("  【\(dev.localizedName)】 フォーマット \(dev.formats.count) 件")
                for f in dev.formats {
                    self.log("    " + Self.describe(f))
                }
            }
            self.setBusy(false)
        }
    }

    static func describe(_ f: AVCaptureDevice.Format) -> String {
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        let fps = f.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 0
        let sub = CMFormatDescriptionGetMediaSubType(f.formatDescription)
        let photo = f.supportedMaxPhotoDimensions.map { "\($0.width)x\($0.height)" }.joined(separator: ",")
        let cs = f.supportedColorSpaces.map { "\($0.rawValue)" }.joined(separator: ",")
        return "\(d.width)x\(d.height) 最大\(Int(fps))fps 形式\(fourCC(sub)) HDR\(f.isVideoHDRSupported ? "○" : "×") 色空間[\(cs)] 写真[\(photo)]"
    }

    static func fourCC(_ v: FourCharCode) -> String {
        let bytes = [UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
        return String(bytes: bytes, encoding: .ascii) ?? "\(v)"
    }

    /// 動画として出せる一番大きいフォーマットで 1 フレームを取り、静止画として保存する。
    func testFrameGrab() {
        setBusy(true)
        sessionQueue.async {
            guard let dev = self.backDevice(.builtInWideAngleCamera) else { self.setBusy(false); return }
            // btp2 など色変換できない形式を除き、通常の 8bit YUV（420f / 420v）の中で一番大きいものを選ぶ
            let yuv: Set<FourCharCode> = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
            let best = dev.formats.filter { yuv.contains(CMFormatDescriptionGetMediaSubType($0.formatDescription)) }.max { a, b in
                let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
                let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
                return Int(da.width) * Int(da.height) < Int(db.width) * Int(db.height)
            }
            self.videoDataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
            self.videoDataOutput.setSampleBufferDelegate(self, queue: self.frameQueue)
            guard self.rebuild(device: dev, outputs: [self.videoDataOutput]) else { self.setBusy(false); return }
            if let best {
                do {
                    try dev.lockForConfiguration()
                    dev.activeFormat = best
                    dev.unlockForConfiguration()
                } catch { self.log("  フォーマットを設定できませんでした: \(error.localizedDescription)") }
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.header("T2b 動画フレームを静止画に（\(best.map { Self.describe($0) } ?? "?")）")
            // 露出が落ち着くまで少し待ってから 1 フレーム取る
            self.frameQueue.asyncAfter(deadline: .now() + 1.5) {
                self.frameLabel = "T2b"
                self.wantFrame = true
            }
        }
    }

    // MARK: - T3 24MP / 48MP の写真

    enum PhotoRig { case wide, triple }

    func testHighRes(width: Int32, height: Int32, rig: PhotoRig, dispose: Bool = false, raw: Bool = false) {
        setBusy(true)
        sessionQueue.async {
            self.disposeShutterSound = dispose
            let type: AVCaptureDevice.DeviceType = rig == .wide ? .builtInWideAngleCamera : .builtInTripleCamera
            let rigName = rig == .wide ? "メイン単体" : "トリプル（仮想）"
            let label = raw ? "T6" : (dispose ? "T5" : "T3")
            self.header("\(label) \(raw ? "ProRAW" : "写真") \(width)x\(height)（\(rigName)）\(dispose ? "＋音の破棄" : "")")
            guard let dev = self.backDevice(type) else {
                self.log("  このカメラ構成がありません")
                self.setBusy(false)
                return
            }
            guard self.rebuild(device: dev, outputs: [self.photoOutput]) else { self.setBusy(false); return }
            // 目標の寸法を写真で出せるフォーマットのうち、動画寸法が大きいものを選ぶ
            let candidates = dev.formats.filter { f in
                f.supportedMaxPhotoDimensions.contains { $0.width == width && $0.height == height }
            }
            guard let fmt = candidates.last else {
                let all = Set(dev.formats.flatMap { $0.supportedMaxPhotoDimensions.map { "\($0.width)x\($0.height)" } })
                self.log("  \(width)x\(height) を出せるフォーマットがありません。出せる写真寸法: \(all.sorted().joined(separator: ", "))")
                self.setBusy(false)
                return
            }
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = fmt
                dev.unlockForConfiguration()
            } catch { self.log("  フォーマットを設定できませんでした: \(error.localizedDescription)") }
            self.log("  使うフォーマット: \(Self.describe(fmt))")
            let target = CMVideoDimensions(width: width, height: height)
            self.photoOutput.maxPhotoDimensions = target
            self.photoOutput.maxPhotoQualityPrioritization = .quality
            if !self.session.isRunning { self.session.startRunning() }
            self.log("  isShutterSoundSuppressionSupported = \(self.photoOutput.isShutterSoundSuppressionSupported)")
            var settings = AVCapturePhotoSettings()
            if raw {
                self.log("  isAppleProRAWSupported = \(self.photoOutput.isAppleProRAWSupported)")
                guard self.photoOutput.isAppleProRAWSupported else {
                    self.log("  この構成では ProRAW が使えません")
                    self.setBusy(false)
                    return
                }
                self.photoOutput.isAppleProRAWEnabled = true
                let rawTypes = self.photoOutput.availableRawPhotoPixelFormatTypes
                guard let rawType = rawTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) else {
                    self.log("  ProRAW の形式が見つかりません（RAW 形式 \(rawTypes.map { Self.fourCC($0) }.joined(separator: ","))）")
                    self.setBusy(false)
                    return
                }
                self.log("  ProRAW の形式: \(Self.fourCC(rawType))")
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else {
                self.photoOutput.isAppleProRAWEnabled = false
            }
            settings.maxPhotoDimensions = target
            settings.photoQualityPrioritization = .quality
            // 構成の切り替え直後は露出が合っていないので少し待つ
            self.sessionQueue.asyncAfter(deadline: .now() + 1.0) {
                self.capturePhoto(settings, label: label)
            }
        }
    }

    func capturePhoto(_ settings: AVCapturePhotoSettings, label: String) {
        // 映像のつながりが無いまま撮ると例外で落ちるので、先に確かめる
        guard let conn = photoOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
            log("  写真の出力がカメラにつながっていません")
            setBusy(false)
            return
        }
        photoLabel = label
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    // MARK: - T4 録画（MovieFileOutput / AssetWriter）

    /// 4K・60fps・HDR を優先して選ぶ。無ければ取れる中で一番近いもの。
    func pickVideoFormat(_ dev: AVCaptureDevice) -> AVCaptureDevice.Format? {
        func score(_ f: AVCaptureDevice.Format) -> Int {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let fps = f.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 0
            var s = 0
            if d.width == 3840 && d.height == 2160 { s += 100 }
            if fps >= 60 { s += 50 }
            if f.supportedColorSpaces.contains(.HLG_BT2020) { s += 25 }
            return s
        }
        return dev.formats.max { score($0) < score($1) }
    }

    func applyVideoFormat(_ dev: AVCaptureDevice, _ fmt: AVCaptureDevice.Format) {
        do {
            try dev.lockForConfiguration()
            dev.activeFormat = fmt
            let fps = fmt.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 30
            let use = min(60, fps)
            let dur = CMTime(value: 1, timescale: CMTimeScale(use))
            dev.activeVideoMinFrameDuration = dur
            dev.activeVideoMaxFrameDuration = dur
            if fmt.supportedColorSpaces.contains(.HLG_BT2020) { dev.activeColorSpace = .HLG_BT2020 }
            dev.unlockForConfiguration()
            log("  使うフォーマット: \(Self.describe(fmt)) / \(Int(use))fps / 色空間 \(dev.activeColorSpace.rawValue)")
        } catch { log("  フォーマットを設定できませんでした: \(error.localizedDescription)") }
    }

    func testMovieFile() {
        setBusy(true)
        sessionQueue.async {
            self.movieLabel = "T4a"
            self.header("T4a 録画（AVCaptureMovieFileOutput、3 秒）")
            guard let dev = self.backDevice(.builtInWideAngleCamera) else { self.setBusy(false); return }
            guard self.rebuild(device: dev, outputs: [self.movieOutput]) else { self.setBusy(false); return }
            if let fmt = self.pickVideoFormat(dev) { self.applyVideoFormat(dev, fmt) }
            if let conn = self.movieOutput.connection(with: .video) {
                let codecs = self.movieOutput.availableVideoCodecTypes.map { $0.rawValue }
                self.log("  使える形式: \(codecs.joined(separator: ", "))")
                if self.movieOutput.availableVideoCodecTypes.contains(.hevc) {
                    self.movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
                }
            }
            if !self.session.isRunning { self.session.startRunning() }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("t4a-\(UUID().uuidString).mov")
            self.sessionQueue.asyncAfter(deadline: .now() + 1.0) {
                guard let conn = self.movieOutput.connection(with: .video), conn.isActive else {
                    self.log("  録画の出力がカメラにつながっていません")
                    self.setBusy(false)
                    return
                }
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
                self.sessionQueue.asyncAfter(deadline: .now() + 3.0) {
                    self.movieOutput.stopRecording()
                }
            }
        }
    }

    func testAssetWriter() {
        setBusy(true)
        sessionQueue.async {
            self.header("T4b 録画（AVAssetWriter、3 秒）")
            guard let dev = self.backDevice(.builtInWideAngleCamera) else { self.setBusy(false); return }
            let tenBit = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            self.videoDataOutput.alwaysDiscardsLateVideoFrames = false
            self.videoDataOutput.setSampleBufferDelegate(self, queue: self.frameQueue)
            guard self.rebuild(device: dev, outputs: [self.videoDataOutput]) else { self.setBusy(false); return }
            if let fmt = self.pickVideoFormat(dev) { self.applyVideoFormat(dev, fmt) }
            if self.videoDataOutput.availableVideoPixelFormatTypes.contains(tenBit) {
                self.videoDataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: tenBit]
                self.log("  画素形式: 10bit")
            } else {
                self.videoDataOutput.videoSettings = nil
                self.log("  画素形式: 10bit が使えないため既定")
            }
            guard let rec = self.videoDataOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov) else {
                self.log("  書き出しの推奨設定が取れませんでした")
                self.setBusy(false)
                return
            }
            self.log("  書き出し設定: 形式 \(rec[AVVideoCodecKey] ?? "?") / 色 \(String(describing: rec[AVVideoColorPropertiesKey] ?? "?"))")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("t4b-\(UUID().uuidString).mov")
            do {
                let w = try AVAssetWriter(outputURL: url, fileType: .mov)
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: rec)
                input.expectsMediaDataInRealTime = true
                input.transform = CGAffineTransform(rotationAngle: .pi / 2)
                guard w.canAdd(input) else { self.log("  書き出しに映像を足せませんでした"); self.setBusy(false); return }
                w.add(input)
                self.frameQueue.sync {
                    self.writer = w
                    self.writerInput = input
                    self.writerStarted = false
                    self.writerURL = url
                    self.writerLabel = "T4b"
                }
            } catch {
                self.log("  書き出しを作れませんでした: \(error.localizedDescription)")
                self.setBusy(false)
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.ask("T4b 録画の開始")
            self.frameQueue.asyncAfter(deadline: .now() + 4.0) {
                self.finishWriter()
            }
        }
    }

    /// frameQueue の上で呼ぶ。
    func finishWriter() {
        guard let w = writer, let input = writerInput, let url = writerURL else { return }
        writer = nil
        writerInput = nil
        input.markAsFinished()
        let label = writerLabel
        if w.status != .writing {
            log("  書き出しが始まっていません（状態 \(w.status.rawValue) \(w.error?.localizedDescription ?? "")）")
            setBusy(false)
            return
        }
        w.finishWriting {
            self.ask("\(label) 録画の終了")
            if let e = w.error { self.log("  書き出しエラー: \(e.localizedDescription)") }
            self.inspectMovie(url, label: label)
        }
    }

    // MARK: - 保存と確認

    func saveImageData(_ data: Data, label: String, isRaw: Bool = false) {
        if isRaw { log("  RAW（DNG）として受け取りました") }
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            log("  保存データの寸法: \(w)x\(h)（\(String(format: "%.1f", Double(w * h) / 1_000_000))MP、\(data.count / 1024)KB）")
        }
        PHPhotoLibrary.shared().performChanges({
            let opts = PHAssetResourceCreationOptions()
            if isRaw { opts.uniformTypeIdentifier = "com.adobe.raw-image" }
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: opts)
        }) { ok, err in
            self.log(ok ? "  写真アプリに保存しました" : "  保存できませんでした: \(err?.localizedDescription ?? "")")
            self.setBusy(false)
        }
    }

    func inspectMovie(_ url: URL, label: String) {
        Task {
            let asset = AVURLAsset(url: url)
            do {
                let tracks = try await asset.loadTracks(withMediaType: .video)
                if let t = tracks.first {
                    let size = try await t.load(.naturalSize)
                    let fps = try await t.load(.nominalFrameRate)
                    let fds = try await t.load(.formatDescriptions)
                    log("  ファイル: \(Int(size.width))x\(Int(size.height)) / \(String(format: "%.2f", fps))fps")
                    for fd in fds {
                        let sub = Self.fourCC(CMFormatDescriptionGetMediaSubType(fd))
                        var info = "  形式 \(sub)"
                        if let ext = CMFormatDescriptionGetExtensions(fd) as? [String: Any] {
                            if let tf = ext[kCMFormatDescriptionExtension_TransferFunction as String] { info += " / 伝達関数 \(tf)" }
                            if let cp = ext[kCMFormatDescriptionExtension_ColorPrimaries as String] { info += " / 原色 \(cp)" }
                            if let atoms = ext[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String: Any] {
                                info += " / 付加情報 [\(atoms.keys.sorted().joined(separator: ","))]"
                                let dv = atoms.keys.contains { $0 == "dvcC" || $0 == "dvvC" || $0 == "dvwC" }
                                info += dv ? " → Dolby Vision の情報あり" : " → Dolby Vision の情報なし"
                            }
                        }
                        log(info)
                    }
                }
            } catch {
                log("  ファイルを読めませんでした: \(error.localizedDescription)")
            }
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { ok, err in
                self.log(ok ? "  写真アプリに保存しました" : "  保存できませんでした: \(err?.localizedDescription ?? "")")
                self.setBusy(false)
            }
        }
    }
}

// MARK: - 写真の受け取り

extension Lab: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        if disposeShutterSound {
            AudioServicesDisposeSystemSoundID(1108)
            log("  撮影直前にシステム音 1108 を破棄しました")
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let label = photoLabel
        if burstLeft > 0 {
            burstLeft -= 1
            if burstLeft == 0 {
                ask("\(label) 連写（5 枚）")
            } else {
                sessionQueue.async { self.burstNext() }
            }
        } else {
            ask("\(label) 写真の撮影")
        }
        if let error {
            log("  撮影エラー: \(error.localizedDescription)")
            setBusy(false)
            return
        }
        let d = photo.resolvedSettings.photoDimensions
        log("  撮影の寸法（設定上）: \(d.width)x\(d.height)")
        guard let data = photo.fileDataRepresentation() else {
            log("  画像データを取り出せませんでした")
            setBusy(false)
            return
        }
        if liveMode {
            livePhotoData = data
            log("  Live Photos の静止画を受け取りました")
            return
        }
        saveImageData(data, label: label, isRaw: photo.isRawPhoto)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingLivePhotoToMovieFileAt outputFileURL: URL, duration: CMTime, photoDisplayTime: CMTime, resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error { log("  Live Photos の動画: \(error.localizedDescription)") }
        liveMovieURL = outputFileURL
        log("  Live Photos の動画 \(String(format: "%.1f", duration.seconds)) 秒")
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        guard liveMode else { return }
        liveMode = false
        guard let data = livePhotoData, let url = liveMovieURL else {
            log("  Live Photos の静止画か動画が揃いませんでした")
            setBusy(false)
            return
        }
        livePhotoData = nil
        liveMovieURL = nil
        PHPhotoLibrary.shared().performChanges({
            let req = PHAssetCreationRequest.forAsset()
            req.addResource(with: .photo, data: data, options: nil)
            let opts = PHAssetResourceCreationOptions()
            opts.shouldMoveFile = true
            req.addResource(with: .pairedVideo, fileURL: url, options: opts)
        }) { ok, err in
            self.log(ok ? "  Live Photos として写真アプリに保存しました" : "  保存できませんでした: \(err?.localizedDescription ?? "")")
            self.setBusy(false)
        }
    }
}

// MARK: - フレームの受け取り（T2b のフレーム保存と T4b の書き出し）

extension Lab: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let w = writer, let input = writerInput {
            let t = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            if !writerStarted {
                guard w.startWriting() else {
                    log("  書き出しを始められませんでした: \(w.error?.localizedDescription ?? "")")
                    writer = nil
                    writerInput = nil
                    setBusy(false)
                    return
                }
                w.startSession(atSourceTime: t)
                writerStarted = true
            }
            if input.isReadyForMoreMediaData { input.append(sampleBuffer) }
            return
        }
        guard wantFrame, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        wantFrame = false
        let label = frameLabel
        ask("\(label) フレームの取得")
        let ci = CIImage(cvPixelBuffer: pb).oriented(.right)
        log("  フレームの寸法: \(CVPixelBufferGetWidth(pb))x\(CVPixelBufferGetHeight(pb))")
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let data = ciContext.jpegRepresentation(of: ci, colorSpace: cs, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95]) else {
            log("  静止画にできませんでした")
            setBusy(false)
            return
        }
        saveImageData(data, label: label)
    }
}

// MARK: - 録画の受け取り（T4a）

extension Lab: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        ask("\(movieLabel) 録画の開始")
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        ask("\(movieLabel) 録画の終了")
        if let error { log("  録画の報告: \(error.localizedDescription)") }
        inspectMovie(outputFileURL, label: movieLabel)
    }
}

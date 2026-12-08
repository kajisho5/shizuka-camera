import AVFoundation

/// T7: 設計書に無い撮影モードの確認（Live Photos、録画中の静止画、連写、前面カメラ、
/// 4K120、スローモーション、ProRes / Apple Log、深度・ポートレート、空間ビデオ）。
extension Lab {

    // MARK: - 写真系

    /// T7a Live Photos（音の破棄なし／あり）
    func testLivePhoto(dispose: Bool) {
        setBusy(true)
        sessionQueue.async {
            self.header("T7a Live Photos\(dispose ? "＋音の破棄" : "")")
            self.configureWide(photo: true)
            self.disposeShutterSound = dispose
            if !self.session.isRunning { self.session.startRunning() }
            self.log("  isLivePhotoCaptureSupported = \(self.photoOutput.isLivePhotoCaptureSupported)")
            guard self.photoOutput.isLivePhotoCaptureSupported else { self.setBusy(false); return }
            self.photoOutput.isLivePhotoCaptureEnabled = true
            let settings = AVCapturePhotoSettings()
            settings.livePhotoMovieFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString).mov")
            self.liveMode = true
            self.livePhotoData = nil
            self.liveMovieURL = nil
            self.sessionQueue.asyncAfter(deadline: .now() + 1.5) {
                self.capturePhoto(settings, label: "T7a")
            }
        }
    }

    /// T7b 録画中に静止画を撮る（音の破棄なし）
    func testStillDuringRecording() {
        setBusy(true)
        sessionQueue.async {
            self.header("T7b 録画中の静止画（4K 録画中に 1 枚）")
            self.disposeShutterSound = false
            guard let dev = self.backDevice(.builtInWideAngleCamera) else { self.setBusy(false); return }
            guard self.rebuild(device: dev, outputs: [self.movieOutput, self.photoOutput]) else { self.setBusy(false); return }
            // 4K で、写真の寸法が動画より大きく取れるフォーマット
            let fmt = dev.formats.first { f in
                let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                return d.width == 3840 && d.height == 2160 && f.supportedMaxPhotoDimensions.count > 1
            }
            if let fmt {
                do {
                    try dev.lockForConfiguration()
                    dev.activeFormat = fmt
                    dev.unlockForConfiguration()
                } catch { self.log("  フォーマットを設定できませんでした") }
                self.log("  使うフォーマット: \(Self.describe(fmt))")
                if let big = fmt.supportedMaxPhotoDimensions.last { self.photoOutput.maxPhotoDimensions = big }
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.movieLabel = "T7b"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("t7b-\(UUID().uuidString).mov")
            self.sessionQueue.asyncAfter(deadline: .now() + 1.0) {
                guard let conn = self.movieOutput.connection(with: .video), conn.isActive else {
                    self.log("  録画の出力がカメラにつながっていません")
                    self.setBusy(false)
                    return
                }
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
                self.sessionQueue.asyncAfter(deadline: .now() + 1.5) {
                    let settings = AVCapturePhotoSettings()
                    settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
                    self.capturePhoto(settings, label: "T7b 録画中の静止画")
                    self.sessionQueue.asyncAfter(deadline: .now() + 2.0) {
                        self.movieOutput.stopRecording()
                    }
                }
            }
        }
    }

    /// T7c 連写（音の破棄あり、48MP を 0.4 秒おきに 5 枚）
    func testBurst() {
        setBusy(true)
        sessionQueue.async {
            self.header("T7c 連写 48MP×5 枚＋音の破棄")
            guard let dev = self.backDevice(.builtInWideAngleCamera) else { self.setBusy(false); return }
            guard self.rebuild(device: dev, outputs: [self.photoOutput]) else { self.setBusy(false); return }
            let target = CMVideoDimensions(width: 8064, height: 6048)
            if let fmt = dev.formats.last(where: { f in f.supportedMaxPhotoDimensions.contains { $0.width == 8064 && $0.height == 6048 } }) {
                do {
                    try dev.lockForConfiguration()
                    dev.activeFormat = fmt
                    dev.unlockForConfiguration()
                } catch { self.log("  フォーマットを設定できませんでした") }
                self.photoOutput.maxPhotoDimensions = target
            }
            if self.photoOutput.isAppleProRAWSupported { self.photoOutput.isAppleProRAWEnabled = false }
            self.photoOutput.maxPhotoQualityPrioritization = .balanced
            self.disposeShutterSound = true
            self.burstLeft = 5
            if !self.session.isRunning { self.session.startRunning() }
            // 前の 1 枚の撮影が終わってから次を撮る（同時に頼むと取りこぼしたため）
            self.sessionQueue.asyncAfter(deadline: .now() + 1.0) { self.burstNext() }
        }
    }

    func burstNext() {
        guard burstLeft > 0 else { return }
        let settings = AVCapturePhotoSettings()
        settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
        settings.photoQualityPrioritization = .balanced
        log("  連写 \(6 - burstLeft) 枚目")
        capturePhoto(settings, label: "T7c")
    }

    /// T7d 前面カメラのフォーマット一覧と、深度・ポートレートの対応
    func listFrontAndDepth() {
        setBusy(true)
        sessionQueue.async {
            self.header("T7d 前面カメラの一覧と、深度・ポートレートの対応")
            for t in [AVCaptureDevice.DeviceType.builtInWideAngleCamera, .builtInTrueDepthCamera] {
                guard let dev = AVCaptureDevice.default(t, for: .video, position: .front) else {
                    self.log("  前面 \(t.rawValue): なし")
                    continue
                }
                self.log("  【前面 \(dev.localizedName)】 フォーマット \(dev.formats.count) 件")
                for f in dev.formats { self.log("    " + Self.describe(f)) }
            }
            // 深度・ポートレート：背面の仮想カメラと前面の TrueDepth で、写真出力に付けたときの対応を見る
            let checks: [(String, AVCaptureDevice?)] = [
                ("背面デュアル広角", self.backDevice(.builtInDualWideCamera)),
                ("背面トリプル", self.backDevice(.builtInTripleCamera)),
                ("前面 TrueDepth", AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)),
            ]
            for (name, dev) in checks {
                guard let dev else { self.log("  \(name): なし"); continue }
                self.session.beginConfiguration()
                for i in self.session.inputs { self.session.removeInput(i) }
                for o in self.session.outputs { self.session.removeOutput(o) }
                self.session.sessionPreset = .photo
                if let input = try? AVCaptureDeviceInput(device: dev), self.session.canAddInput(input) { self.session.addInput(input) }
                if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }
                self.session.commitConfiguration()
                self.log("  \(name): 深度 \(self.photoOutput.isDepthDataDeliverySupported) / ポートレートの切り抜き \(self.photoOutput.isPortraitEffectsMatteDeliverySupported)")
            }
            self.configureWide(photo: true)
            self.setBusy(false)
        }
    }

    // MARK: - 動画系

    enum VideoMode { case fourK120, fourK120HLG, slowMo240, proResLog, proRes4K30, logHEVC, spatial }

    /// T7e〜h 録画（3 秒）。モードごとにフォーマット・形式を選ぶ
    func testVideoMode(_ mode: VideoMode) {
        setBusy(true)
        sessionQueue.async {
            let (label, title): (String, String) = {
                switch mode {
                case .fourK120: return ("T7e1", "4K・120fps（SDR）")
                case .fourK120HLG: return ("T7e2", "4K・120fps（HDR・HLG）")
                case .slowMo240: return ("T7f", "1080p・240fps（スローモーション）")
                case .proResLog: return ("T7g1", "ProRes・Apple Log 4K60")
                case .proRes4K30: return ("T7g2", "ProRes・Apple Log 4K30")
                case .logHEVC: return ("T7g3", "Apple Log を HEVC で 4K60")
                case .spatial: return ("T7h", "空間ビデオ")
                }
            }()
            self.header("\(label) 録画 \(title)（3 秒）")
            self.movieLabel = label
            let type: AVCaptureDevice.DeviceType = mode == .spatial ? .builtInDualWideCamera : .builtInWideAngleCamera
            guard let dev = self.backDevice(type) else {
                self.log("  カメラがありません: \(type.rawValue)")
                self.setBusy(false)
                return
            }
            guard self.rebuild(device: dev, outputs: [self.movieOutput]) else { self.setBusy(false); return }

            func dims(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
            func maxFPS(_ f: AVCaptureDevice.Format) -> Double { f.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 0 }
            let x422 = FourCharCode(0x78343232) // 'x422'

            var fmt: AVCaptureDevice.Format?
            var fps: Double = 30
            var colorSpace: AVCaptureColorSpace?
            switch mode {
            case .fourK120:
                fmt = dev.formats.last { dims($0).width == 3840 && dims($0).height == 2160 && maxFPS($0) >= 120
                    && CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange }
                fps = 120
            case .fourK120HLG:
                // x422 は ProRes しか記録できず、4K120 の ProRes を始めると落ちた。HEVC で HDR を記録できる x420 を選ぶ
                let x420 = FourCharCode(0x78343230) // 'x420'
                fmt = dev.formats.last { dims($0).width == 3840 && dims($0).height == 2160 && maxFPS($0) >= 120
                    && CMFormatDescriptionGetMediaSubType($0.formatDescription) == x420 && $0.supportedColorSpaces.contains(.HLG_BT2020) }
                fps = 120
                colorSpace = .HLG_BT2020
            case .slowMo240:
                fmt = dev.formats.last { dims($0).width == 1920 && dims($0).height == 1080 && maxFPS($0) >= 240 }
                fps = 240
            case .proResLog, .logHEVC:
                fmt = dev.formats.last { dims($0).width == 3840 && dims($0).height == 2160 && maxFPS($0) >= 60
                    && CMFormatDescriptionGetMediaSubType($0.formatDescription) == x422 && $0.supportedColorSpaces.contains(.appleLog) }
                fps = 60
                colorSpace = .appleLog
            case .proRes4K30:
                fmt = dev.formats.first { dims($0).width == 3840 && dims($0).height == 2160 && maxFPS($0) < 60
                    && CMFormatDescriptionGetMediaSubType($0.formatDescription) == x422 && $0.supportedColorSpaces.contains(.appleLog) }
                fps = 30
                colorSpace = .appleLog
            case .spatial:
                fmt = dev.formats.last { $0.isSpatialVideoCaptureSupported }
                fps = 30
            }
            guard let fmt else {
                self.log("  このモードに合うフォーマットがありません")
                self.setBusy(false)
                return
            }
            self.log("  フレームレートの範囲: \(fmt.videoSupportedFrameRateRanges.map { "\($0.minFrameRate)〜\($0.maxFrameRate)" }.joined(separator: ", "))")
            do {
                try dev.lockForConfiguration()
                self.step("\(label) フォーマットを設定")
                dev.activeFormat = fmt
                let use = min(fps, maxFPS(fmt))
                let dur = CMTime(value: 1, timescale: CMTimeScale(use))
                // 範囲外の値を入れると例外で落ちるので、入るかを先に確かめる
                let fits = fmt.videoSupportedFrameRateRanges.contains { $0.minFrameDuration <= dur && dur <= $0.maxFrameDuration }
                if fits {
                    self.step("\(label) フレームレートを \(Int(use))fps に設定")
                    dev.activeVideoMinFrameDuration = dur
                    dev.activeVideoMaxFrameDuration = dur
                } else {
                    self.log("  \(Int(use))fps はこのフォーマットの範囲外のため設定しません")
                }
                if let colorSpace, fmt.supportedColorSpaces.contains(colorSpace) {
                    self.step("\(label) 色空間を \(colorSpace.rawValue) に設定")
                    dev.activeColorSpace = colorSpace
                }
                dev.unlockForConfiguration()
                self.log("  使うフォーマット: \(Self.describe(fmt)) / \(Int(use))fps / 色空間 \(dev.activeColorSpace.rawValue)")
            } catch {
                self.log("  フォーマットを設定できませんでした: \(error.localizedDescription)")
            }
            if let conn = self.movieOutput.connection(with: .video) {
                let codecs = self.movieOutput.availableVideoCodecTypes
                self.log("  使える形式: \(codecs.map { $0.rawValue }.joined(separator: ", "))")
                if mode == .proResLog {
                    // 4K60 の ProRes を本体に記録し始めると落ちた（T7g1）。外部の保存先が要る見込み（未確認）なので始めない
                    self.log("  4K60 の ProRes は本体への記録で落ちたため、録画を始めません（外部の保存先が要る見込み）")
                    self.setBusy(false)
                    return
                }
                if mode == .proRes4K30 {
                    if let pr = [AVVideoCodecType.proRes422HQ, .proRes422].first(where: { codecs.contains($0) }) {
                        self.step("\(label) 記録形式を \(pr.rawValue) に設定")
                        self.movieOutput.setOutputSettings([AVVideoCodecKey: pr], for: conn)
                        self.log("  ProRes で記録: \(pr.rawValue)")
                    } else {
                        self.log("  ProRes が使えません（保存先の容量や接続の条件があるかもしれない）")
                    }
                } else if codecs.contains(.hevc) {
                    self.step("\(label) 記録形式を HEVC に設定")
                    self.movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
                } else {
                    // 狙った記録形式が使えないまま始めると落ちるので、始めずに理由を残す
                    self.log("  このフォーマットでは HEVC で記録できないため、録画を始めません（使えるのは ProRes だけ）")
                    self.setBusy(false)
                    return
                }
            }
            if mode == .spatial {
                self.log("  フォーマットの isSpatialVideoCaptureSupported = \(fmt.isSpatialVideoCaptureSupported)")
                if let conn = self.movieOutput.connection(with: .video), conn.isVideoStabilizationSupported {
                    self.step("\(label) 手ぶれ補正を cinematicExtendedEnhanced に設定")
                    conn.preferredVideoStabilizationMode = .cinematicExtendedEnhanced
                }
                self.log("  movieOutput.isSpatialVideoCaptureSupported = \(self.movieOutput.isSpatialVideoCaptureSupported)")
                if self.movieOutput.isSpatialVideoCaptureSupported { self.movieOutput.isSpatialVideoCaptureEnabled = true }
            } else if self.movieOutput.isSpatialVideoCaptureSupported {
                self.movieOutput.isSpatialVideoCaptureEnabled = false
            }
            self.step("\(label) カメラを動かす")
            if !self.session.isRunning { self.session.startRunning() }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-\(UUID().uuidString).mov")
            self.sessionQueue.asyncAfter(deadline: .now() + 1.0) {
                guard let conn = self.movieOutput.connection(with: .video), conn.isActive else {
                    self.log("  録画の出力がカメラにつながっていません")
                    self.setBusy(false)
                    return
                }
                self.step("\(label) 録画を始める")
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
                self.sessionQueue.asyncAfter(deadline: .now() + 3.0) {
                    self.step("\(label) 録画を止める")
                    self.movieOutput.stopRecording()
                }
            }
        }
    }
}

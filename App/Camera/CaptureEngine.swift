import AVFoundation
import AudioToolbox
import UIKit

/// カメラの状態のうち、画面に出すもの。CaptureEngine がメインスレッドで渡す。
struct CameraState: Equatable {
    var running = false
    var front = false
    /// 倍率のボタン（画面の表示の倍率。例 0.5、1、2、4）
    var zoomPresets: [Double] = [1]
    var displayZoom: Double = 1
    var minDisplayZoom: Double = 1
    var maxDisplayZoom: Double = 1
    var torchAvailable = false
    var torchOn = false
    var locked = false
    var exposureBias: Float = 0
    var minBias: Float = -2
    var maxBias: Float = 2
}

/// 撮影の結果
enum CaptureResult {
    case success(Data)
    case failure(String)
}

/// AVCaptureSession を専用のキューで扱う（docs/01 §5 の CaptureEngine）。
/// 画面はセッションを直接触らず、ここに頼む。状態は onState でメインスレッドに返す。
final class CaptureEngine: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "shizuka.capture.session")
    private let photoOutput = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var processors: [Int64: PhotoProcessor] = [:]
    private var state = CameraState()
    private var configured = false
    private var subjectObserver: NSObjectProtocol?
    private var runtimeObserver: NSObjectProtocol?

    /// 状態が変わったとき（メインスレッドで呼ぶ）
    var onState: (@MainActor (CameraState) -> Void)?

    // MARK: - 開始・停止

    /// 前回の状態（前面／背面、倍率、ライト）でセッションを組み立てて動かす
    func start(front: Bool, zoom: Double, torch: Bool) {
        queue.async {
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }
                self.session.commitConfiguration()
                self.photoOutput.maxPhotoQualityPrioritization = .quality
                self.configured = true
                self.observeRuntimeErrors()
            }
            self.useCamera(front: front)
            self.applyZoom(display: zoom, ramp: false)
            if torch { self.applyTorch(true) }
            if !self.session.isRunning { self.session.startRunning() }
            self.state.running = self.session.isRunning
            self.publish()
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.state.running = false
            self.state.torchOn = false
            self.publish()
        }
    }

    /// プレビューの層を受け取る（向きの計算に使う）。メインスレッドから呼ぶ。
    func attach(previewLayer: AVCaptureVideoPreviewLayer) {
        queue.async {
            self.previewLayer = previewLayer
            self.makeRotationCoordinator()
        }
    }

    // MARK: - カメラの選択

    /// 背面は倍率を滑らかに切り替えられる仮想カメラを優先する（docs/03 §3）
    private func findCamera(front: Bool) -> AVCaptureDevice? {
        if front {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        for t in types {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    private func useCamera(front: Bool) {
        guard let dev = findCamera(front: front) ?? findCamera(front: !front),
              let newInput = try? AVCaptureDeviceInput(device: dev) else { return }
        session.beginConfiguration()
        if let input { session.removeInput(input) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
            device = dev
        } else if let input, session.canAddInput(input) {
            session.addInput(input)
        }
        session.commitConfiguration()

        // 写真の寸法：Phase 0 で無音を確かめた 12MP（4032×3024）を使う。
        // 24MP／48MP の切り替えは Phase 2（F3）で入れる。
        if let d = device {
            let dims = d.activeFormat.supportedMaxPhotoDimensions
            let target = dims.first { $0.width == 4032 && $0.height == 3024 }
                ?? dims.filter { Int($0.width) * Int($0.height) <= 4032 * 3024 }.max { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
                ?? dims.first
            if let target { photoOutput.maxPhotoDimensions = target }
        }

        state.front = device?.position == .front
        state.locked = false
        state.exposureBias = 0
        state.torchOn = false
        if let d = device {
            state.minBias = max(d.minExposureTargetBias, -2)
            state.maxBias = min(d.maxExposureTargetBias, 2)
            state.torchAvailable = d.hasTorch
        }
        configureZoomRange()
        resetFocus()
        observeSubjectArea()
        makeRotationCoordinator()
    }

    func switchCamera() {
        queue.async {
            self.useCamera(front: !self.state.front)
            self.applyZoom(display: 1, ramp: false)
            self.publish()
        }
    }

    private func makeRotationCoordinator() {
        guard let device else { return }
        let layer = previewLayer
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
    }

    // MARK: - 倍率（F5）

    /// 画面の表示の倍率 = videoZoomFactor × displayVideoZoomFactorMultiplier
    private var multiplier: Double {
        guard let device else { return 1 }
        return Double(device.displayVideoZoomFactorMultiplier)
    }

    private func configureZoomRange() {
        guard let device else { return }
        let m = multiplier
        let minF = Double(device.minAvailableVideoZoomFactor)
        var presets: [Double] = [minF * m]
        for f in device.virtualDeviceSwitchOverVideoZoomFactors { presets.append(f.doubleValue * m) }
        // メインのカメラの 2 倍（中央の切り出し）
        let mainDisplay = presets.count > 1 ? presets[1] : presets[0]
        presets.append(mainDisplay * 2)
        let maxF = Double(device.maxAvailableVideoZoomFactor)
        let top = min(maxF * m, max(presets.max() ?? 1, 1) * 2.5)
        presets = Array(Set(presets.map { ($0 * 10).rounded() / 10 })).filter { $0 <= top }.sorted()
        if device.position == .front { presets = [presets.first ?? 1] }
        state.zoomPresets = presets
        state.minDisplayZoom = minF * m
        state.maxDisplayZoom = top
    }

    /// 倍率を変える。ボタンは滑らかに、ピンチはそのまま。
    func setZoom(display: Double, ramp: Bool) {
        queue.async {
            self.applyZoom(display: display, ramp: ramp)
            self.publish()
        }
    }

    private func applyZoom(display: Double, ramp: Bool) {
        guard let device else { return }
        let clamped = min(max(display, state.minDisplayZoom), state.maxDisplayZoom)
        let factor = CGFloat(clamped / multiplier)
        do {
            try device.lockForConfiguration()
            if ramp {
                device.ramp(toVideoZoomFactor: factor, withRate: 8)
            } else {
                device.videoZoomFactor = factor
            }
            device.unlockForConfiguration()
            state.displayZoom = clamped
        } catch {
            // 設定できなかったときは今の倍率のまま（表示も変えない）
        }
    }

    // MARK: - ピントと明るさ（F4）

    /// 画面のタップ（point はカメラの座標 0〜1）。lock なら合わせたあと固定する。
    func focus(at point: CGPoint, lock: Bool) {
        queue.async {
            guard let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                    let mode: AVCaptureDevice.FocusMode = lock ? .autoFocus : .continuousAutoFocus
                    if device.isFocusModeSupported(mode) { device.focusMode = mode }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    let mode: AVCaptureDevice.ExposureMode = lock ? .autoExpose : .continuousAutoExposure
                    if device.isExposureModeSupported(mode) { device.exposureMode = mode }
                }
                device.setExposureTargetBias(0, completionHandler: nil)
                device.isSubjectAreaChangeMonitoringEnabled = !lock
                device.unlockForConfiguration()
                self.state.locked = lock
                self.state.exposureBias = 0
                self.publish()
            } catch {}
        }
    }

    /// ロックを外して画面の中央で自動に戻す
    func unlock() {
        queue.async {
            self.resetFocus()
            self.publish()
        }
    }

    private func resetFocus() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            let center = CGPoint(x: 0.5, y: 0.5)
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = center }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = center }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.setExposureTargetBias(0, completionHandler: nil)
            device.isSubjectAreaChangeMonitoringEnabled = false
            device.unlockForConfiguration()
            state.locked = false
            state.exposureBias = 0
        } catch {}
    }

    /// 明るさを変える（上下になぞる）。EV で ±2 まで。
    func setExposureBias(_ bias: Float) {
        queue.async {
            guard let device = self.device else { return }
            let b = min(max(bias, self.state.minBias), self.state.maxBias)
            do {
                try device.lockForConfiguration()
                device.setExposureTargetBias(b, completionHandler: nil)
                device.unlockForConfiguration()
                self.state.exposureBias = b
                self.publish()
            } catch {}
        }
    }

    /// タップで合わせたあと被写体が大きく変わったら、ロックしていなければ中央の自動に戻す
    private func observeSubjectArea() {
        if let subjectObserver { NotificationCenter.default.removeObserver(subjectObserver) }
        guard let device else { return }
        subjectObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: device, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard !self.state.locked else { return }
                self.resetFocus()
                self.publish()
            }
        }
    }

    private func observeRuntimeErrors() {
        runtimeObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let err = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            // メディアの仕組みが作り直されたときは動かし直す
            if err?.code == .mediaServicesWereReset {
                self.queue.async {
                    if !self.session.isRunning { self.session.startRunning() }
                    self.state.running = self.session.isRunning
                    self.publish()
                }
            }
        }
    }

    // MARK: - ライト（F6）

    func setTorch(_ on: Bool) {
        queue.async {
            self.applyTorch(on)
            self.publish()
        }
    }

    private func applyTorch(_ on: Bool) {
        guard let device, device.hasTorch else { state.torchOn = false; return }
        do {
            try device.lockForConfiguration()
            if on, device.isTorchAvailable {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
            state.torchOn = device.torchMode == .on
        } catch {
            state.torchOn = false
        }
    }

    // MARK: - 撮影（F1）

    /// 無音で 1 枚撮る。willCapture は撮れる瞬間（合図を出す時）、done は保存用のデータができた時（どちらもメインスレッド）。
    func capturePhoto(willCapture: @escaping @MainActor () -> Void, done: @escaping @MainActor (CaptureResult) -> Void) {
        queue.async {
            guard let conn = self.photoOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
                Task { @MainActor in done(.failure("カメラの準備ができていません")) }
                return
            }
            if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture, conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            settings.flashMode = .off
            let id = settings.uniqueID
            // 受け取りが終わったら控えを消す。エンジンはアプリの間ずっとあるので強く持ってよい
            let processor = PhotoProcessor(willCapture: willCapture) { result in
                self.queue.async { self.processors[id] = nil }
                Task { @MainActor in done(result) }
            }
            self.processors[id] = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private func publish() {
        let s = state
        let cb = onState
        Task { @MainActor in cb?(s) }
    }
}

/// 1 枚ごとの撮影の受け取り。無音化はここで行う（docs/03 §2.2.3、方式の差し替えの境界）。
private final class PhotoProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let willCapture: @MainActor () -> Void
    private let completion: (CaptureResult) -> Void
    private var data: Data?
    private var errorText: String?

    init(willCapture: @escaping @MainActor () -> Void, completion: @escaping (CaptureResult) -> Void) {
        self.willCapture = willCapture
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        // 撮影の直前にシステムのシャッター音（1108）を破棄する。Phase 0 で日本モデルの実機で無音を確かめた方式。
        // Apple の公式資料に無い挙動なので、効かなくなったら動画フレームの切り出し（約 12MP）に差し替える。
        AudioServicesDisposeSystemSoundID(1108)
        let cb = willCapture
        Task { @MainActor in cb() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            errorText = error.localizedDescription
        } else if let d = photo.fileDataRepresentation() {
            data = d
        } else {
            errorText = "画像のデータを取り出せませんでした"
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let data {
            completion(.success(data))
        } else {
            completion(.failure(errorText ?? error?.localizedDescription ?? "撮影できませんでした"))
        }
    }
}

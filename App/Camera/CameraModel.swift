import AVFoundation
import ImageIO
import Observation
import Photos
import UIKit

/// カメラ画面の状態。CaptureEngine から受け取った状態を持ち、画面の操作を CaptureEngine に頼む。
@MainActor
@Observable
final class CameraModel {
    enum Permission { case unknown, allowed, denied }

    let engine = CaptureEngine()
    let library = PhotoLibrary()
    let settings: AppSettings

    private(set) var cam = CameraState()
    private(set) var permission: Permission = .unknown
    /// 直近の写真のサムネイル（無ければ空の枠）
    private(set) var thumbnail: UIImage?
    /// 仕上げ中（撮ってから保存が終わるまで）の枚数
    private(set) var inFlight = 0
    /// 撮れたときの合図（画面を一瞬暗くする）を出す回数。変わるたびに画面が反応する
    private(set) var flashCount = 0
    /// ピントの枠（画面の座標）と、出した時刻
    private(set) var focusPoint: CGPoint?
    private(set) var focusStamp = Date()
    /// タイマーのカウント中の残り秒
    private(set) var countdown: Int?
    /// 画面の上に一時的に出す知らせ（保存できなかったときなど）
    private(set) var notice: String?

    private var countdownTask: Task<Void, Never>?
    private var pinchBase: Double?
    private var dragStartBias: Float = 0
    private var dragging = false
    private var noticeTask: Task<Void, Never>?

    /// 仕上げ中にさらに撮れる上限（これ以上はシャッターを薄くして待つ。docs/01 §6）
    static let maxInFlight = 3
    var shutterEnabled: Bool { permission == .allowed && cam.running && inFlight < Self.maxInFlight }

    init(settings: AppSettings) {
        self.settings = settings
        engine.onState = { [weak self] s in
            self?.apply(s)
        }
    }

    private func apply(_ s: CameraState) {
        cam = s
        // 前回の状態として覚える（F6、docs/01 §7）
        settings.front = s.front
        if s.running { settings.zoom = s.displayZoom }
    }

    // MARK: - 開始

    /// 初回案内のあと・起動のたびに呼ぶ。カメラの許可を求めてから動かす。
    func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permission = .allowed
        case .notDetermined:
            permission = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        default:
            permission = .denied
        }
        guard permission == .allowed else { return }
        engine.start(front: settings.front, zoom: settings.zoom, torch: settings.torch)
        await loadLatestThumbnail()
    }

    func stop() {
        cancelCountdown()
        engine.stop()
    }

    func loadLatestThumbnail() async {
        guard let latest = library.albumAssets().first else { return }
        thumbnail = await library.thumbnail(for: latest, size: CGSize(width: 144, height: 144))
    }

    // MARK: - 撮影（F1・F6 のタイマー）

    func shutterPressed() {
        if countdown != nil {
            cancelCountdown()
            return
        }
        guard shutterEnabled else { return }
        if settings.timer > 0 {
            startCountdown(settings.timer)
        } else {
            takePhoto()
        }
    }

    private func startCountdown(_ seconds: Int) {
        countdown = seconds
        countdownTask = Task { [weak self] in
            var left = seconds
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                left -= 1
                if left > 0 { self.countdown = left }
            }
            guard let self, !Task.isCancelled else { return }
            self.countdown = nil
            self.takePhoto()
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    private func takePhoto() {
        inFlight += 1
        engine.capturePhoto(willCapture: { [weak self] in
            self?.signalCaptured()
        }, done: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let data):
                Task { await self.finish(data) }
            case .failure(let text):
                self.inFlight -= 1
                self.show(notice: text)
            }
        })
    }

    /// 撮れたときの合図（音の代わり）：軽い振動と画面を一瞬暗くする。どちらも設定で切れる。
    private func signalCaptured() {
        if settings.haptic {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if settings.dim { flashCount += 1 }
    }

    private func finish(_ data: Data) async {
        // サムネイルは保存を待たずに出す（体感で待たせない。F1）
        let thumb = await Task.detached(priority: .userInitiated) { Self.makeThumbnail(data) }.value
        if let thumb { thumbnail = thumb }
        do {
            try await library.savePhoto(data)
        } catch {
            show(notice: error.localizedDescription)
        }
        inFlight -= 1
    }

    nonisolated private static func makeThumbnail(_ data: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 200,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    func show(notice text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: - ピント・明るさ（F4）

    func tap(at viewPoint: CGPoint, devicePoint: CGPoint) {
        guard permission == .allowed else { return }
        if cam.locked {
            // ロック中のタップは解除（F4）
            focusPoint = nil
            engine.unlock()
            return
        }
        focusPoint = viewPoint
        focusStamp = Date()
        engine.focus(at: devicePoint, lock: false)
    }

    func longPress(at viewPoint: CGPoint, devicePoint: CGPoint) {
        guard permission == .allowed else { return }
        focusPoint = viewPoint
        focusStamp = Date()
        engine.focus(at: devicePoint, lock: true)
        if settings.haptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    /// 上になぞると明るく、下になぞると暗く。150pt で 1EV。
    func verticalDrag(_ dy: CGFloat, ended: Bool) {
        guard permission == .allowed else { return }
        if !dragging {
            dragging = true
            dragStartBias = cam.exposureBias
        }
        let bias = dragStartBias - Float(dy / 150)
        engine.setExposureBias(bias)
        if ended { dragging = false }
    }

    // MARK: - 倍率（F5）

    func selectZoom(_ value: Double) {
        engine.setZoom(display: value, ramp: true)
    }

    func pinch(_ scale: CGFloat, ended: Bool) {
        let base = pinchBase ?? cam.displayZoom
        pinchBase = ended ? nil : base
        engine.setZoom(display: base * Double(scale), ramp: false)
    }

    /// ボタンで選ばれている倍率（ピンチで間の値のときは一番近い下のボタン）
    var activePreset: Double {
        let z = (cam.displayZoom * 10).rounded() / 10
        return cam.zoomPresets.last { $0 <= z + 0.05 } ?? cam.zoomPresets.first ?? 1
    }

    // MARK: - トグル（F6）

    func toggleTorch() {
        let on = !cam.torchOn
        settings.torch = on
        engine.setTorch(on)
    }

    func switchCamera() {
        cancelCountdown()
        focusPoint = nil
        settings.torch = false
        engine.switchCamera()
    }

    func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

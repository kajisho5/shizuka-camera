import AVFoundation
import Observation

/// 外部ストレージへの記録（F29。AVExternalStorageDevice、iOS 17 から）。つないだときだけ記録先に出す。
/// 録ったファイルは外部ストレージに残し、写真アプリには入れない（docs/06 §3.3）
@MainActor
@Observable
final class ExternalStorage {
    /// いまつながっていて、記録に使える機器（無ければ nil）
    private(set) var device: AVExternalStorageDevice?
    /// つながっているが、記録に向かないとシステムが言っている（遅いなど）
    private(set) var notRecommended = false
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// この機種で外部ストレージを使えるか
    let supported = AVExternalStorageDeviceDiscoverySession.isSupported

    init() {
        guard supported, let session = AVExternalStorageDeviceDiscoverySession.shared else { return }
        observation = session.observe(\.externalStorageDevices, options: [.initial, .new]) { [weak self] s, _ in
            let devices = s.externalStorageDevices
            Task { @MainActor in self?.update(devices) }
        }
    }

    private func update(_ devices: [AVExternalStorageDevice]) {
        let connected = devices.filter(\.isConnected)
        device = connected.first { !$0.isNotRecommendedForCaptureUse } ?? connected.first
        notRecommended = device?.isNotRecommendedForCaptureUse ?? false
    }

    /// 画面に出す名前
    var name: String { device?.displayName ?? "外部ストレージ" }

    /// 空き容量（バイト。読めなければ nil）
    var freeSize: Int? {
        guard let s = device?.freeSize, s >= 0 else { return nil }
        return s
    }

    enum Failure: LocalizedError {
        case denied
        case noDevice
        case noURL
        case noAccess

        var errorDescription: String? {
            switch self {
            case .denied: return "外部ストレージへの保存が許可されていません。設定アプリで許可してください。"
            case .noDevice: return "外部ストレージが見つかりません。"
            case .noURL: return "外部ストレージに保存先を作れませんでした。"
            case .noAccess: return "外部ストレージに書き込めませんでした。"
            }
        }
    }

    /// 次のファイルの場所（DCF の名前。使うあいだ startAccessingSecurityScopedResource を呼んだ状態で返す）。
    /// 使い終えたら stopAccessingSecurityScopedResource を呼ぶこと
    func nextMovieURL() async throws -> URL {
        switch AVExternalStorageDevice.authorizationStatus {
        case .authorized:
            break
        case .notDetermined:
            guard await AVExternalStorageDevice.requestAccess() else { throw Failure.denied }
        default:
            throw Failure.denied
        }
        guard let device, device.isConnected else { throw Failure.noDevice }
        guard let url = try device.nextAvailableURLs(withPathExtensions: ["mov"]).first else { throw Failure.noURL }
        guard url.startAccessingSecurityScopedResource() else { throw Failure.noAccess }
        return url
    }
}

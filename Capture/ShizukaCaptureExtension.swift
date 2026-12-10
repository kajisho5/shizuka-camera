import LockedCameraCapture
import SwiftUI

/// ロック中に開くカメラ（F10）。画面はアプリのカメラ画面（S-01・S-02）と同じものを使う。
/// 起動したらすぐにファインダーを出す（出さないとシステムに終了させられる）。
/// https://developer.apple.com/documentation/lockedcameracapture/creating-a-camera-experience-for-the-lock-screen
@main
struct ShizukaCaptureExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            LockedCameraView(session: session)
        }
    }
}

struct LockedCameraView: View {
    @State private var settings: AppSettings
    @State private var model: CameraModel

    init(session: LockedCameraCaptureSession) {
        // 拡張の入れ物の設定は使い捨て。毎回アプリから渡された設定で始める
        let s = AppSettings(defaults: UserDefaults(suiteName: "locked-capture") ?? .standard)
        if let ctx = ShizukaCaptureIntent.appContext { s.apply(ctx) } else { s.apply(AppSettings.lockedDefault) }
        _settings = State(initialValue: s)
        let ref = ModelRef()
        let host = HostActions(
            locked: true,
            openURL: { url in Self.open(session, [LockedRequest.urlKey: url.absoluteString], ref) },
            openSystemSettings: { Self.open(session, [LockedRequest.key: LockedRequest.systemSettings.rawValue], ref) },
            openApp: { req in Self.open(session, [LockedRequest.key: req.rawValue], ref) }
        )
        let m = CameraModel(settings: s, host: host, lockedStore: LockedStore(directory: session.sessionContentURL))
        ref.model = m
        _model = State(initialValue: m)
    }

    var body: some View {
        CameraScreen(model: model, settings: settings)
    }

    /// ロックを外してアプリを開く（ロック中ならシステムが認証を求める）
    @MainActor
    private static func open(_ session: LockedCameraCaptureSession, _ info: [String: String], _ ref: ModelRef) {
        let activity = NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)
        activity.userInfo = info
        Task { @MainActor in
            do {
                try await session.openApplication(for: activity)
            } catch {
                // 開けなかった理由を画面に出す（Apple の資料のとおり failureReason を見せる）
                let reason = (error as? LocalizedError)?.failureReason ?? error.localizedDescription
                ref.model?.show(notice: "アプリを開けませんでした（\(reason)）")
            }
        }
    }
}

/// 拡張の操作から、あとで作るカメラの状態に知らせを出すための参照
@MainActor
private final class ModelRef {
    weak var model: CameraModel?
}

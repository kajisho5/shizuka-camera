import ExtensionKit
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
    /// アプリから渡された設定を読み終えたか（読み終えてからカメラを動かす）
    @State private var ready = false

    init(session: LockedCameraCaptureSession) {
        Warmup.start(locked: true)
        // 拡張の入れ物の設定は使い捨て。毎回アプリから渡された設定で始める
        let s = AppSettings(defaults: UserDefaults(suiteName: "locked-capture") ?? .standard)
        s.apply(AppSettings.lockedDefault)
        _settings = State(initialValue: s)
        let ref = ModelRef()
        let host = HostActions(
            locked: true,
            openURL: { url in Self.open(session, [LockedRequest.urlKey: url.absoluteString], ref) },
            openSystemSettings: { Self.open(session, [LockedRequest.key: LockedRequest.systemSettings.rawValue], ref) },
            openApp: { req in Self.open(session, [LockedRequest.key: req.rawValue], ref) },
            beginBackgroundWork: { name in
                let work = ExpiringWork(name: name)
                return { work.end() }
            }
        )
        let m = CameraModel(settings: s, host: host, lockedStore: LockedStore(directory: session.sessionContentURL))
        ref.model = m
        _model = State(initialValue: m)
    }

    var body: some View {
        Group {
            if ready {
                CameraScreen(model: model, settings: settings)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .task {
            // アプリがまだ設定を渡していない（入れてから一度も開いていない）ときは nil。そのときは既定の設定で撮る。
            // 読めなかったときも撮れないよりはよいので既定で始め、そのことを知らせる
            do {
                if let ctx = try await ShizukaCaptureIntent.appContext { settings.apply(ctx) }
            } catch {
                model.show(notice: "アプリの設定を読めなかったので、最初の設定で開きました")
            }
            ready = true
        }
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
                // システムの文（英語のことがある）は記録にだけ残し、画面には短い日本語で伝える
                AppLog.error("ロック中のカメラからアプリを開く", error)
                ref.model?.show(notice: "アプリを開けませんでした。もう一度試してください。")
            }
        }
    }
}

/// 拡張の操作から、あとで作るカメラの状態に知らせを出すための参照
@MainActor
private final class ModelRef {
    weak var model: CameraModel?
}

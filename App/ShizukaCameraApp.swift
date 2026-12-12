import LockedCameraCapture
import SwiftUI

@main
struct ShizukaCameraApp: App {
    @State private var settings: AppSettings
    @State private var model: CameraModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let s = AppSettings()
        _settings = State(initialValue: s)
        _model = State(initialValue: CameraModel(settings: s, host: .app))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if settings.onboarded {
                    CameraScreen(model: model, settings: settings)
                } else {
                    OnboardingScreen {
                        // 「続ける」のあと、カメラ画面が出たところでカメラの許可を尋ねる
                        settings.onboarded = true
                    }
                }
            }
            // ロック中の拡張に今の設定を渡す（F10。拡張はアプリの設定を読めない）
            .task(id: settings.context) {
                try? await ShizukaCaptureIntent.updateAppContext(settings.context)
            }
            // ロック中の拡張から「アプリを開く」で来たとき
            .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { activity in
                handleLocked(activity)
            }
            // ロック中に撮って、写真アプリに入れられなかったものを移す。写真の許可を尋ねることがあるので、
            // 初回案内が終わってから（案内の上で尋ねない）。案内を終えたときにも 1 回移す
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active, settings.onboarded else { return }
                importLocked()
            }
            .onChange(of: settings.onboarded) { _, done in
                guard done, scenePhase == .active else { return }
                importLocked()
            }
            .task {
                await LockedImport.watch {
                    guard settings.onboarded, scenePhase == .active else { return }
                    importLocked()
                }
            }
        }
    }

    private func importLocked() {
        Task {
            if await LockedImport.run(model.library) > 0 {
                await model.loadLatestThumbnail()
            }
        }
    }

    private func handleLocked(_ activity: NSUserActivity) {
        if let s = activity.userInfo?[LockedRequest.urlKey] as? String, let url = URL(string: s) {
            HostActions.app.openURL(url)
            return
        }
        guard let raw = activity.userInfo?[LockedRequest.key] as? String, let req = LockedRequest(rawValue: raw) else { return }
        switch req {
        case .settings: model.wantsSettings = true
        case .viewer: model.wantsViewer = true
        case .systemSettings: HostActions.app.openSystemSettings()
        }
    }
}

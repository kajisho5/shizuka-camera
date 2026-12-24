import LockedCameraCapture
import SwiftUI

@main
struct ShizukaCameraApp: App {
    @State private var settings: AppSettings
    @State private var model: CameraModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Warmup.start(locked: false)
        let s = AppSettings()
        // App Store のスクリーンショット用の場面（シミュレータだけ）：初回案内を出さず、画面を出す前にモードを決めておく
        //（出したあとでモードを変えると、開いておいた「写り」の帯が閉じる）
        if let scene = StoreDemo.scene {
            s.onboarded = true
            s.zoom = 1
            if !StoreDemo.review { s.mode = scene == 2 ? .video : scene == 4 ? .document : .photo }
        }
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
            .background { LockedContextSender(settings: settings) }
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
        // スクリーンショット用の場面では、写真の許可を尋ねない
        guard !StoreDemo.active else { return }
        Task {
            let out = await LockedImport.run(model.library)
            if out.moved > 0 {
                await model.loadLatestThumbnail()
            }
            if out.unreadable > 0 {
                model.show(notice: "ロック中に撮ったビデオ \(out.unreadable) 本は読めなかったので、ファイルアプリの「Sotto」→「\(PhotoLibrary.rescueFolder)」に移しました", seconds: 8)
            }
            // 許可が無いことは、アプリを開いているあいだ 1 回だけ知らせる（開くたびに出さない。L7）
            if out.denied, !Self.deniedNoticeShown {
                Self.deniedNoticeShown = true
                model.show(notice: "ロック中に撮った分を写真アプリに入れられません。設定アプリ→Sotto→写真で許可してください。", seconds: 8)
            } else if out.failed, !out.denied, !Self.failedNoticeShown {
                // 許可のほかの理由で入らなかった分も、アプリを開いているあいだ 1 回だけ知らせる（次に開いたときにやり直す）
                Self.failedNoticeShown = true
                model.show(notice: "ロック中に撮った分の一部を、写真アプリに入れられませんでした。空き容量を確かめてください。", seconds: 8)
            }
        }
    }

    /// ロック中に撮った分を入れられない（許可が無い）ことを知らせたか（L7）
    @MainActor private static var deniedNoticeShown = false
    /// ロック中に撮った分の一部が、許可のほかの理由で入らなかったことを知らせたか
    @MainActor private static var failedNoticeShown = false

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

/// ロック中の拡張に今の設定を渡す（F10。拡張はアプリの設定を読めない）。
/// ピンチのあいだは倍率が続けて変わるので、落ち着いてから 1 回だけ渡す。アプリを離れるときは待たない
/// （すぐにロック画面から開いても、最後の設定で始まるように）
private struct LockedContextSender: View {
    let settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .task(id: settings.context) {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await send()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .inactive else { return }
                Task { await send() }
            }
    }

    private func send() async {
        try? await ShizukaCaptureIntent.updateAppContext(settings.context)
    }
}

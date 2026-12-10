import SwiftUI

@main
struct ShizukaCameraApp: App {
    @State private var settings: AppSettings
    @State private var model: CameraModel

    init() {
        let s = AppSettings()
        _settings = State(initialValue: s)
        _model = State(initialValue: CameraModel(settings: s))
    }

    var body: some Scene {
        WindowGroup {
            if settings.onboarded {
                CameraScreen(model: model, settings: settings)
            } else {
                OnboardingScreen {
                    // 「続ける」のあと、カメラ画面が出たところでカメラの許可を尋ねる
                    settings.onboarded = true
                }
            }
        }
    }
}

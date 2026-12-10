import AppIntents
import SwiftUI
import WidgetKit

@main
struct ShizukaControls: WidgetBundle {
    var body: some Widget {
        ShizukaCameraControl()
    }
}

/// コントロールセンター・ロック画面・カメラコントロールに置くボタン（F10）。
/// 押すとロック中の拡張（ロックしていなければアプリ）でカメラ画面が開く。
struct ShizukaCameraControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.seventhwell.ShizukaCamera.camera") {
            ControlWidgetButton(action: ShizukaCaptureIntent()) {
                Label("しずかカメラ", systemImage: "camera.fill")
            }
        }
        .displayName("しずかカメラ")
        .description("ロックを外さずに、音の出ないカメラを開きます。")
    }
}

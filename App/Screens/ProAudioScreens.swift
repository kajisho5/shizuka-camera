import AVFoundation
import SwiftUI

// プロの追加 F35（音と記録の情報）の画面：S-03-audio（音）と S-03-slate（スレート）

/// S-03-audio 音（記録形式のシートの中で進む画面）
struct AudioSettingsScreen: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            // マイクの選択（F17）もこの画面に入れる（B3。記録形式のシートの「音」の 1 行から来る）
            Section {
                NavigationLink {
                    MicList(model: model)
                } label: {
                    LabeledContent("マイク", value: model.currentMic.name)
                }
                // 許可していないときは、その場で設定アプリへ行けるようにする（D6）
                if model.micDenied {
                    Button("設定アプリを開く") { model.openSystemSettings() }
                        .accessibilityHint("マイクの使用を許可します")
                }
            } footer: {
                if model.micDenied {
                    Text("マイクの使用が許可されていないので、音なしで録ります。設定アプリで許可できます。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            // 音の形式・メーター（F35）は、無音を確かめるまで Experimental.enabled のときだけ（A1）
            if Experimental.enabled {
                if model.cam.pro.audioSettable {
                    AudioFormatSection(settings: settings)
                } else {
                    Section {
                        EmptyView()
                    } footer: {
                        Text("この記録形式・マイクでは、音の形式を変えられません（カメラの標準で記録します）。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                AudioMeterSection(settings: settings)
                if case .port = model.currentMic {
                    InputGainSection()
                }
            }
        }
        .navigationTitle("音")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 形式・チャンネル・サンプルレート
private struct AudioFormatSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("形式", selection: $settings.audioFormat) {
                ForEach(AudioFormatChoice.allCases) { Text($0.name).tag($0) }
            }
            Picker("チャンネル", selection: $settings.audioChannels) {
                ForEach(AudioChannelsChoice.allCases) { Text($0.name).tag($0) }
            }
            Picker("サンプルレート", selection: $settings.audioRate) {
                ForEach(AudioRecordSettings.sampleRates, id: \.self) { Text(AudioRecordSettings.rateText($0)).tag($0) }
            }
        } header: {
            Text("記録")
        } footer: {
            Text("リニア PCM は圧縮しない音で、ファイルが少し大きくなります。LUT・写りを当てて録るときは AAC です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// メーターの形と基準
private struct AudioMeterSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("メーター", selection: $settings.audioMeter) {
                ForEach(AudioMeterKind.allCases) { Text($0.name).tag($0) }
            }
            Picker("基準", selection: $settings.audioReference) {
                Text("−18 dBFS").tag(-18)
                Text("−20 dBFS").tag(-20)
            }
        } header: {
            Text("メーター")
        } footer: {
            Text("VU は平均の大きさ、PPM は一瞬の山を細かく出し、山の印を少し残します。基準の位置に目印を出します。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 入力の大きさ（外部マイクのときだけ。システムが変えられると言うときだけ動かせる）
private struct InputGainSection: View {
    @State private var gain: Float = AVAudioSession.sharedInstance().inputGain
    @State private var error: String?
    private var settable: Bool { AVAudioSession.sharedInstance().isInputGainSettable }

    var body: some View {
        Section {
            if settable {
                HStack {
                    Slider(value: $gain, in: 0...1, onEditingChanged: { editing in
                        if !editing { apply() }
                    })
                    .accessibilityLabel("入力の大きさ")
                    .accessibilityValue("\(Int((gain * 100).rounded()))%")
                    Text("\(Int((gain * 100).rounded()))%")
                        .font(.body.monospacedDigit())
                        .frame(minWidth: 48, alignment: .trailing)
                }
            } else {
                Text("このマイクでは、入力の大きさを変えられません。")
                    .foregroundStyle(Theme.secondaryText)
            }
        } header: {
            Text("入力の大きさ")
        } footer: {
            if let error {
                Text(error).foregroundStyle(Theme.secondaryText)
            } else {
                Text("外部マイクの入力の大きさです（0〜100%。デシベルでは示せません）。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func apply() {
        do {
            try AVAudioSession.sharedInstance().setInputGain(gain)
            error = nil
        } catch {
            self.error = "入力の大きさを変えられませんでした（\(error.localizedDescription)）"
            gain = AVAudioSession.sharedInstance().inputGain
        }
    }
}

/// S-03-slate スレート
struct SlateSheet: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let take = model.lastTake {
                    LastTakeSection(take: take) { on in Task { await model.setGoodTake(on) } }
                }
                NextTakeSection(slate: $settings.slate)
            }
            .navigationTitle("スレート")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// 直前のテイク
private struct LastTakeSection: View {
    let take: TakeRecord
    let setGood: (Bool) -> Void

    var body: some View {
        Section {
            LabeledContent(take.name, value: Timelapse.clock(take.seconds))
            LabeledContent("ファイル名", value: take.fileName)
            if take.assetID != nil {
                Toggle("良いテイク", isOn: Binding(get: { take.good }, set: { setGood($0) }))
            }
        } header: {
            Text("直前のテイク")
        } footer: {
            Text(take.assetID != nil ? "良いテイクは、写真アプリでお気に入りの印が付きます。" : "ファイルアプリ・外部に保存したテイクには印を付けられません。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 次のテイク
private struct NextTakeSection: View {
    @Binding var slate: Slate

    var body: some View {
        Section {
            field("作品名", text: $slate.title, ascii: false)
            field("カメラ", text: $slate.camera, ascii: true)
            field("リール", text: $slate.reel, ascii: true)
            field("シーン", text: $slate.scene, ascii: true)
            Stepper(value: $slate.take, in: 1...999) {
                LabeledContent("テイク", value: "\(slate.take)")
            }
            field("メモ", text: $slate.note, ascii: false)
        } header: {
            Text("次のテイク")
        } footer: {
            Text("録画を止めると、テイクが 1 つ進みます。カメラ・リール・シーンはファイル名に使うので英数字です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func field(_ title: String, text: Binding<String>, ascii: Bool) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(ascii ? .asciiCapable : .default)
                .textInputAutocapitalization(ascii ? .characters : .never)
                .autocorrectionDisabled()
        }
    }
}

/// スレートの印（F35。数値の帯の下の左）。押すと S-03-slate
struct SlateChip: View {
    let slate: Slate
    /// 数値の帯の 2 行目に入れる短い形（「S1 T3」。B4）
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(compact ? "S\(slate.scene) T\(slate.take)" : "シーン \(slate.scene)・テイク \(slate.take)", systemImage: "movieclapper")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, compact ? 10 : 14)
                .frame(minHeight: 30)
                .camGlass(Capsule(), fallback: Theme.surf, interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer { Text("シーン \(slate.scene)・テイク \(slate.take)") }
        .accessibilityLabel("スレート、シーン \(slate.scene)、テイク \(slate.take)")
    }
}

/// タイムコード（F35。数値の帯の下の右）。録画中は地を赤に
struct TimecodeChip: View {
    let recording: Bool
    let fps: Int
    let seconds: (Date) -> Double

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let text = TimecodeMode.text(seconds: seconds(ctx.date), fps: fps)
            let label = Text("TC \(text)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
            Group {
                if recording {
                    label.background(Capsule().fill(Color.red.opacity(0.85)))
                } else {
                    label.camGlass(Capsule())
                }
            }
            .accessibilityLabel("タイムコード \(text)")
        }
    }
}

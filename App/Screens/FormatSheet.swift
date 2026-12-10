import SwiftUI

/// S-03 記録形式（シート）。選んだ瞬間に効くので「完了」は置かない（design-spec §2）。
/// 機種が対応しない形式は行ごと出さない（F13：押せないのではなく出ない）。
/// Phase 2 は HEIF 24MP／48MP とビデオの解像度・フレームレート・色。ProRAW・縦横比・連写・ProRes・マイクは後のフェーズで足す。
struct FormatSheet: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if settings.mode == .video {
                    videoForm
                } else {
                    photoForm
                }
            }
            .navigationTitle(settings.mode == .video ? "ビデオの記録形式" : "写真の記録形式")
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

    // MARK: - 写真

    private var cam: CameraState { model.cam }

    private var photoForm: some View {
        List {
            Section {
                if cam.front || cam.photoOptions.isEmpty {
                    // 選べるものが 1 つだけのとき（前面、24MP／48MP に対応しない機種）
                    row(title: cam.formatLabel, detail: "\(cam.photoWidth) × \(cam.photoHeight)", selected: true) {}
                } else {
                    ForEach(cam.photoOptions) { r in
                        row(title: r.label, detail: "\(r.dimensions.width) × \(r.dimensions.height)",
                            selected: cam.photoResolution == r) {
                            settings.photoResolution = r
                        }
                    }
                }
            } footer: {
                Text(photoNote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private var photoNote: String {
        if cam.front {
            return "前面カメラは \(megapixels)MP で記録します。24MP・48MP は背面カメラで選べます。"
        }
        if cam.photoOptions.isEmpty {
            return "この機種では \(megapixels)MP で記録します。"
        }
        var lines: [String] = []
        if cam.photoOptions.contains(.mp48) {
            lines.append(cam.ultraWideIn48 ? "48MP のあいだ、倍率は 0.5・1・2 倍になります。" : "48MP のあいだ、倍率は 1・2 倍になります。")
            if let t = cam.telephotoZoom, cam.photoOptions.contains(.mp24) {
                lines.append("望遠（\(t.zoomLabel) 倍）を使うときは 24MP で記録します。")
            }
        }
        lines.append("変えた形式は、次に撮る写真から使います。")
        return lines.joined(separator: "\n")
    }

    private var megapixels: Int {
        Int((Double(cam.photoWidth) * Double(cam.photoHeight) / 1_000_000).rounded())
    }

    private func row(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(Color.primary)
                    Text(detail)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - ビデオ

    /// いま使っている記録形式（カメラが録れる形式に合わせたもの）
    private var current: VideoSpec { cam.video ?? settings.video }

    private var resolutions: [VideoResolution] {
        VideoResolution.allCases.filter { r in cam.videoOptions.contains { $0.resolution == r } }
    }

    /// この解像度で選べるフレームレート（色は問わない。選んだ色で録れないときは SDR にする）
    private var frameRates: [Int] {
        VideoSpec.frameRates.filter { f in cam.videoOptions.contains { $0.resolution == current.resolution && $0.fps == f } }
    }

    private var hdrAvailable: Bool {
        cam.videoOptions.contains(VideoSpec(resolution: current.resolution, fps: current.fps, hdr: true))
    }

    @ViewBuilder
    private var videoForm: some View {
        if cam.videoOptions.isEmpty {
            List {
                Text("このカメラで録れる記録形式が見つかりません。")
                    .foregroundStyle(Theme.secondaryText)
            }
        } else {
            Form {
                Section("解像度") {
                    Picker("解像度", selection: Binding(get: { current.resolution }, set: { choose(resolution: $0) })) {
                        ForEach(resolutions) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section("フレームレート") {
                    Picker("フレームレート", selection: Binding(get: { current.fps }, set: { choose(fps: $0) })) {
                        ForEach(frameRates, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                if hdrAvailable {
                    Section {
                        Picker("色", selection: Binding(get: { current.hdr }, set: { choose(hdr: $0) })) {
                            Text("SDR").tag(false)
                            Text("HDR").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    } header: {
                        Text("色")
                    } footer: {
                        Text("HDR は Dolby Vision で記録します。形式は HEVC です。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
    }

    /// 選んだ組み合わせが録れないときは、近いもの（フレームレートを保ち、色を SDR に）にする
    private func choose(resolution: VideoResolution? = nil, fps: Int? = nil, hdr: Bool? = nil) {
        var s = current
        if let resolution { s.resolution = resolution }
        if let fps { s.fps = fps }
        if let hdr { s.hdr = hdr }
        if !cam.videoOptions.contains(s) { s.hdr = false }
        if !cam.videoOptions.contains(s) {
            let same = cam.videoOptions.filter { $0.resolution == s.resolution && $0.hdr == s.hdr }
            if let near = same.min(by: { abs($0.fps - s.fps) < abs($1.fps - s.fps) }) { s = near }
        }
        guard cam.videoOptions.contains(s) else { return }
        settings.video = s
    }
}

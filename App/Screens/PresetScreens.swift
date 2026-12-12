import SwiftUI

/// S-03-preset プリセット（記録形式のシートの右上から）。一覧・いまの設定を保存・編集（並べ替え・削除）
struct PresetListScreen: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    @State private var naming = false
    @State private var newName = ""
    @State private var deleting: IndexSet?

    var body: some View {
        List {
            Section {
                ForEach(settings.presets) { p in
                    Button {
                        model.applyPreset(p)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundStyle(Color.primary)
                                Text(p.summary)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            if isCurrent(p) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isCurrent(p) ? .isSelected : [])
                }
                .onMove { settings.presets.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { deleting = $0 }
            } footer: {
                Text(settings.presets.isEmpty
                     ? "プリセットはまだありません。いまの記録形式・音・手動の値を名前を付けて覚えられます。"
                     : "プリセットを選ぶと、記録形式と音に加えて、手動の明るさ・色・絞りも戻します。")
                    .foregroundStyle(Theme.secondaryText)
            }
            Section {
                Button("いまの設定を保存…") {
                    newName = "プリセット \(settings.presets.count + 1)"
                    naming = true
                }
                .disabled(model.cam.recording)
            }
        }
        .navigationTitle("プリセット")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !settings.presets.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
        .alert("いまの設定を保存", isPresented: $naming) {
            TextField("名前", text: $newName)
            Button("キャンセル", role: .cancel) {}
            Button("保存") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                let p = model.makePreset(name: name.isEmpty ? "プリセット \(settings.presets.count + 1)" : name)
                settings.presets.append(p)
                settings.presetSelected = p.id
            }
        }
        .alert("プリセットを保存できませんでした。", isPresented: $settings.presetSaveFailed) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("プリセットを削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("削除", role: .destructive) {
                if let d = deleting { settings.presets.remove(atOffsets: d) }
                deleting = nil
            }
            Button("キャンセル", role: .cancel) { deleting = nil }
        }
    }

    /// いまの記録形式・音・手動の値がプリセットと同じか（選んだあとで変えたら印を外す）
    private func isCurrent(_ p: ProPreset) -> Bool {
        var now = model.makePreset(name: p.name)
        now.id = p.id
        return now == p
    }
}

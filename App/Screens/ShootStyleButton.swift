import SwiftUI

/// 倍率の左のボタン（案1。2026-12-24）。写真では撮影方法（1 枚・連写・ナイトモードなど）、ビデオでは種類（通常・スローなど）を選ぶ。
/// 押すと一覧が出て、選んだものの名前がボタンに残る。1 枚・通常のほかを選んでいるあいだは、白地に黒
struct ShootStyleButton: View {
    let model: CameraModel
    @Bindable var settings: AppSettings
    /// ボタンに使える幅（倍率のカプセルとの間を除いた、左の空き）
    let free: CGFloat
    @Environment(\.deviceTurn) private var turn
    @Environment(\.isEnabled) private var enabled

    /// 名前を出すときの幅と、名前の入らない狭い画面で記号だけにするときの幅
    private static let nameWidth: CGFloat = 64
    private static let symbolWidth: CGFloat = 44

    private var showsName: Bool { free >= Self.nameWidth }
    private var width: CGFloat { showsName ? Self.nameWidth : Self.symbolWidth }

    var body: some View {
        if model.isVideo {
            let kind = settings.videoKind
            let look = face(kind.short, symbol: kind.symbol, turns: kind.shortTurns, on: kind != .normal)
            if let by = model.videoKindFixed {
                fixed(look, title: "ビデオの種類", value: kind.kindName, symbol: kind.symbol, why: "\(by)では、ビデオの種類を選べません")
            } else if model.videoKinds.count > 1 {
                picker(look, title: "ビデオの種類", value: kind.kindName, symbol: kind.symbol) {
                    ForEach(model.videoKinds) { k in
                        item(k.kindName, note: k.hint, symbol: k.symbol, on: k == kind, off: nil) { model.setVideoKind(k) }
                    }
                }
                .disabled(model.recordBusy)
            }
        } else {
            let kind = model.shootShown
            let look = face(kind.short, symbol: kind.symbol, turns: kind.shortTurns, on: kind != .single)
            if let by = model.shootFixed {
                fixed(look, title: "撮影方法", value: kind.name, symbol: kind.symbol, why: "\(by)では、撮影方法を選べません")
            } else {
                picker(look, title: "撮影方法", value: kind.name, symbol: kind.symbol) {
                    ForEach(model.shootKinds) { k in
                        item(k.name, note: k.hint, symbol: k.symbol, on: k == kind, off: model.shootOffReason(k)) { choose(k) }
                    }
                    if kind == .longExposure {
                        Divider()
                        Picker(selection: $settings.longExposureSeconds) {
                            ForEach(AppSettings.longExposureChoices, id: \.self) { Text("\($0) 秒").tag($0) }
                        } label: {
                            Label("露光の長さ", systemImage: "hourglass")
                        }
                        .pickerStyle(.menu)
                    }
                }
                .disabled(model.bestShotBusy)
            }
        }
    }

    private func choose(_ kind: ShootKind) {
        if let text = model.setShoot(kind) {
            model.show(notice: text)
        } else if kind == .burst, settings.timer > 0 {
            model.show(notice: "タイマーがオンのあいだは、1 枚ずつ撮ります")
        }
    }

    /// 一覧の 1 行。いまのカメラで使えないものは薄くして、名前の下に理由を出す
    private func item(_ name: String, note: String?, symbol: String, on: Bool, off: String?, choose: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in choose() })) {
            Text(name)
            if let note = off ?? note { Text(note) }
            Image(systemName: symbol)
        }
        .disabled(off != nil)
    }

    /// 一覧を出すボタン。見た目はメニューの外（background）で描く（ラベルに描くと、選んだあとに消えたままになることがある。CameraTopBar の「…」と同じ）
    private func picker<Items: View>(_ look: some View, title: String, value: String, symbol: String,
                                     @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            Color.clear
                .frame(width: width, height: 44)
                .contentShape(Rectangle())
        }
        // 下から開いても、上から同じ順に並べる
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .background {
            look
                .opacity(enabled ? 1 : 0.45)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityShowsLargeContentViewer { Label("\(title) \(value)", systemImage: symbol) }
    }

    /// 選べない撮り方のとき：消さずに薄くして残し、押すと理由を出す（案2）
    private func fixed(_ look: some View, title: String, value: String, symbol: String, why: String) -> some View {
        Button {
            model.show(notice: why)
        } label: {
            look
                .opacity(0.45)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue("使用できません。" + why)
        .accessibilityHint("ダブルタップで理由を出します")
        .accessibilityShowsLargeContentViewer { Label("\(title) \(value)", systemImage: symbol) }
    }

    /// ボタンの見た目。横に持つと文字を回す。3 文字を超える名前は横ではカプセルの高さに収まらないので、記号にする
    private func face(_ short: String, symbol: String, turns: Bool, on: Bool) -> some View {
        ZStack {
            if showsName && (turns || abs(turn) != 90) {
                Text(short)
                    .font(.footnote.weight(.bold))
                    .lineLimit(1)
                    .fixedSize()
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .foregroundStyle(on ? Color.black : Theme.ink)
        .rotatesWithDevice()
        .frame(width: width, height: 34)
        .camGlass(Capsule(), fill: on ? Theme.ink : nil)
    }
}

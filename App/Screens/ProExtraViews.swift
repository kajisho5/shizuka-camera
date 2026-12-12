import SwiftUI

// プロの追加 F33〜F36 のカメラ画面の部品（design-spec §10）。CameraScreen の式が大きくならないよう、ここに分けた

/// タイムラプスの間隔のカプセル（記録形式の右）。押すと間隔と長さを選ぶ
struct TimelapseIntervalChip: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Menu {
            Picker("間隔", selection: $settings.timelapseInterval) {
                ForEach(Timelapse.intervals, id: \.self) { Text(Timelapse.intervalText($0)).tag($0) }
            }
            Picker("長さ", selection: $settings.timelapseLength) {
                ForEach(Timelapse.lengths, id: \.self) { Text(Timelapse.lengthText($0)).tag($0) }
            }
        } label: {
            Text(Timelapse.intervalText(settings.timelapseInterval))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .camGlass(Capsule(), fallback: Theme.surf, interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("タイムラプスの間隔")
        .accessibilityValue("\(Timelapse.intervalText(settings.timelapseInterval))、\(Timelapse.lengthText(settings.timelapseLength))")
    }
}

/// タイムラプスを撮っているあいだの 1 行（「380 コマ・ビデオ 0:12・あと 17:20」）
struct TimelapseStatus: View {
    let frames: Int
    let videoSeconds: Double
    let remaining: () -> Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let rest = remaining()
            let text = "\(frames) コマ・ビデオ \(Timelapse.clock(videoSeconds))" + (rest.map { "・あと \(Timelapse.clock($0))" } ?? "")
            Text(text)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 30)
                .camGlass(Capsule())
                .accessibilityLabel(text)
        }
    }
}

/// 録画中に画面を暗くするボタン（F33。録画中の右下）
struct DimButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "moon.fill")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.ink)
                .rotatesWithDevice()
                .frame(width: 48, height: 48)
                .camGlass(Circle(), fallback: Theme.surf, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("画面を暗くする")
        .accessibilityHint("録画は続きます")
    }
}

/// 画面を暗くしているあいだの覆い（F33）。プレビューを 12% の明るさにし、操作を全部隠す。
/// 最初に触れたときは元に戻すだけ（録画は止めない）
struct DimCover: View {
    let start: Date?
    let restore: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.88)
            VStack(spacing: 12) {
                if let start {
                    ElapsedText(start: start)
                }
                Text("画面を暗くしています")
                    .font(.headline)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Text("触れると元に戻ります。録画は続いています")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: restore)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("画面を暗くしています。録画中")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("ダブルタップで元に戻す")
        .accessibilityAction(.default, restore)
    }
}

/// 録画の経過時間（赤い点と時間）
private struct ElapsedText: View {
    let start: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text(Timelapse.clock(ctx.date.timeIntervalSince(start)))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.red)
            }
        }
    }
}

/// 撮る向きを固定している印（F33。数値の帯の下の左）
struct OrientationLockMark: View {
    let landscape: Bool

    var body: some View {
        Label(landscape ? "向き：横で固定" : "向き：縦で固定", systemImage: "lock.rotation")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .camGlass(Capsule())
    }
}

// MARK: - F34 確認の道具

/// 偽色の凡例（数値の帯の下。色見本と言葉）
struct FalseColorLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            ForEach(FalseColorBand.allCases, id: \.self) { b in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(red: b.rgb.0, green: b.rgb.1, blue: b.rgb.2))
                        .frame(width: 10, height: 10)
                    Text(b.name)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 26)
        .camGlass(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("フォルスカラー。" + FalseColorBand.allCases.map { "\($0.colorName)は\($0.name)" }.joined(separator: "、"))
    }
}

/// RGB の明るさの分布（150×80）。色ごとの山と、右上に色ごとの白とびの印（白とびした色だけ塗る）
struct RGBHistogramView: View {
    let frame: AssistFrame

    private static let colors: [Color] = [
        Color(red: 1, green: 0.27, blue: 0.23), Color(red: 0.19, green: 0.82, blue: 0.35), Color(red: 0.04, green: 0.52, blue: 1),
    ]
    private static let letters = ["R", "G", "B"]

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { ctx, size in
                for (c, bins) in frame.rgb.enumerated() where bins.count > 1 {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: size.height))
                    for (i, v) in bins.enumerated() {
                        let x = size.width * CGFloat(i) / CGFloat(bins.count - 1)
                        p.addLine(to: CGPoint(x: x, y: size.height * (1 - CGFloat(v))))
                    }
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    p.closeSubpath()
                    ctx.fill(p, with: .color(Self.colors[c].opacity(0.45)))
                    ctx.blendMode = .screen
                }
            }
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { c in
                    let on = c < frame.clipped.count && frame.clipped[c]
                    Text(Self.letters[c])
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(on ? Color.black : Self.colors[c])
                        .frame(width: 13, height: 13)
                        .background(RoundedRectangle(cornerRadius: 3).fill(on ? Self.colors[c] : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Self.colors[c], lineWidth: 1))
                }
            }
        }
        .padding(6)
        .frame(width: 150, height: 80)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RGB のヒストグラム")
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        let names = ["赤", "緑", "青"]
        let hit = frame.clipped.enumerated().filter { $0.element }.map { names[$0.offset] }
        return hit.isEmpty ? "白とびなし" : hit.joined(separator: "・") + "が白とびしています"
    }
}

/// セーフエリアの大きさ（F34。表示の帯の「枠」の下）
struct SafeAreaStepper: View {
    @Binding var percent: Int

    var body: some View {
        HStack(spacing: 12) {
            Text("セーフエリア")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.dim)
            Spacer(minLength: 0)
            stepButton("minus", enabled: percent > 5) { percent = max(5, percent - 5) }
            Text("\(percent)%")
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 52)
            stepButton("plus", enabled: percent < 100) { percent = min(100, percent + 5) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("セーフエリアの大きさ")
        .accessibilityValue("\(percent)%")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: percent = min(100, percent + 5)
            case .decrement: percent = max(5, percent - 5)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.surf))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// ピント送り（F34。ピントの帯の下の段）：位置 1〜3 と移す時間。押すとその位置へなめらかに移し、長押しで今のピントを覚え直す。
/// まだ覚えていない位置は、押すと今のピントを覚える
struct RackFocusRow: View {
    let positions: [Float?]
    /// いまのピントの位置（0〜1）
    let current: Float?
    let duration: Double
    let go: (Int) -> Void
    let store: (Int) -> Void
    let setDuration: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    slot(i)
                }
            }
            HStack(spacing: 6) {
                Text("移す時間")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.dim)
                ForEach(RackFocus.durations, id: \.self) { d in
                    let on = abs(d - duration) < 0.01
                    Button {
                        setDuration(d)
                    } label: {
                        Text(RackFocus.durationText(d))
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(on ? Color.black : Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(Capsule().fill(on ? Theme.ink : Theme.surf))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("移す時間 \(RackFocus.durationText(d))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func slot(_ i: Int) -> some View {
        let p = i < positions.count ? positions[i] : nil
        let here = p.map { v in current.map { abs($0 - v) < 0.01 } ?? false } ?? false
        let value = p.map { String(format: "%.2f", $0) } ?? "未設定"
        return VStack(spacing: 2) {
            Text("位置 \(i + 1)")
                .font(.caption.weight(.semibold))
            Text(value)
                .font(.caption2.monospacedDigit())
        }
        .foregroundStyle(here ? Color.black : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12).fill(here ? Theme.ink : Theme.surf))
        .contentShape(Rectangle())
        .onTapGesture { if p == nil { store(i) } else { go(i) } }
        .onLongPressGesture { store(i) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("位置 \(i + 1)")
        .accessibilityValue(value + (here ? "、いまの位置" : ""))
        .accessibilityHint(p == nil ? "ダブルタップで今のフォーカスを覚える" : "長押しで覚え直す")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if p == nil { store(i) } else { go(i) } }
        .accessibilityAction(named: "今のフォーカスを覚える") { store(i) }
    }
}

// MARK: - F36 特殊なもの

/// 割り当てたボタン（プレビューの右端に縦に 3 つの文字のカプセル。オンは白地に黒）
struct AssignButtonsColumn: View {
    let actions: [AssignAction]
    let isOn: (AssignAction) -> Bool
    let run: (AssignAction) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.offset) { i, a in
                if a != .none {
                    let on = isOn(a)
                    Button {
                        run(a)
                    } label: {
                        Text(a.name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(on ? Color.black : Theme.ink)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 30)
                            .camGlass(Capsule(), fill: on ? Theme.ink : nil, fallback: Theme.surf, interactive: true)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ボタン \(i + 1)、\(a.name)")
                    .accessibilityValue(on ? "オン" : "オフ")
                }
            }
        }
    }
}

/// 伸ばして表示の印（プレビューの左上）
struct DesqueezeChip: View {
    let factor: Double

    var body: some View {
        Text("デスクイーズ \(Desqueeze.name(factor))（記録は伸ばしません）")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .camGlass(Capsule())
    }
}

/// 全面 4:3（F36）：9:16 と 16:9 の切り出しの目安を点線で
struct OpenGateGuides: View {
    let landscape: Bool

    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            let scene = landscape ? CGRect(x: r.midX - r.height / 2, y: r.midY - r.width / 2, width: r.height, height: r.width) : r
            let turn = landscape
                ? CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: .pi / 2).translatedBy(x: -r.midX, y: -r.midY)
                : .identity
            for frame in [GuideFrame.landscape16x9, .portrait9x16] {
                for f in frame.rects(in: scene) {
                    ctx.stroke(Path(f).applying(turn), with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

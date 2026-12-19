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
        .accessibilityShowsLargeContentViewer { Label("画面を暗くする", systemImage: "moon.fill") }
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

// MARK: - F34 確認の道具

/// フォルスカラーの凡例（数値の帯の下。1 行。B4）：色見本と言葉を横に並べる。入る幅なら明るさの範囲（%）も添える。
/// 範囲は読み上げと長押しの「大きな内容の表示」でも確かめられる
struct FalseColorLegend: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static var spoken: String {
        FalseColorBand.allCases.map { "\($0.colorName)は\($0.name)、\($0.rangeText.replacingOccurrences(of: "–", with: "から")) パーセント" }.joined(separator: "。")
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(range: true)
            row(range: false)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 22)
        .background(Rectangle().fill(Color.black.opacity(contrast == .increased || reduceTransparency ? 1 : 0.62)))
        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("フォルスカラー。" + Self.spoken)
        .accessibilityShowsLargeContentViewer {
            Text(FalseColorBand.allCases.map { "\($0.colorName)＝\($0.name) \($0.rangeText)%" }.joined(separator: "\n"))
        }
    }

    private func row(range: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(FalseColorBand.allCases, id: \.self) { b in
                HStack(spacing: 3) {
                    Rectangle()
                        .fill(Color(red: b.rgb.0, green: b.rgb.1, blue: b.rgb.2))
                        .frame(width: 9, height: 9)
                    Text(range ? "\(b.name) \(b.rangeText)" : b.name)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }
}

/// ヒストグラムとウェーブフォームの箱（LP と同じ：暗い半透明の地に細い縁）
struct ScopePanel<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        content
            .background(Rectangle().fill(Color.black.opacity(contrast == .increased || reduceTransparency ? 1 : 0.62)))
            .overlay(Rectangle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .allowsHitTesting(false)
    }
}

/// ヒストグラム（プレビューの左下）。赤・緑・青の山を足し合わせ（加算）、明るさを白い線で。縦に 4 等分の目盛り（LP の drawHist と同じ）
struct HistogramScope: View {
    let frame: AssistFrame

    var body: some View {
        ScopePanel {
            Canvas { ctx, size in
                let w = size.width, h = size.height
                for k in 1..<4 {
                    let x = (w * CGFloat(k) / 4).rounded() + 0.5
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: h))
                    ctx.stroke(p, with: .color(.white.opacity(0.14)), lineWidth: 1)
                }
                let hist = frame.histogram
                guard hist.count == 4 else { return }
                let pad: CGFloat = 4, ih = h - pad * 2
                func path(_ bins: [Float]) -> Path {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: h - pad))
                    for (i, v) in bins.enumerated() {
                        let x = (CGFloat(i) + 0.5) / CGFloat(bins.count) * w
                        p.addLine(to: CGPoint(x: x, y: h - pad - CGFloat(min(1, v)) * ih))
                    }
                    p.addLine(to: CGPoint(x: w, y: h - pad))
                    p.closeSubpath()
                    return p
                }
                var layer = ctx
                layer.blendMode = .plusLighter
                layer.fill(path(hist[0]), with: .color(Color(red: 1, green: 70 / 255, blue: 60 / 255).opacity(0.55)))
                layer.fill(path(hist[1]), with: .color(Color(red: 60 / 255, green: 220 / 255, blue: 90 / 255).opacity(0.5)))
                layer.fill(path(hist[2]), with: .color(Color(red: 70 / 255, green: 120 / 255, blue: 1).opacity(0.6)))
                ctx.stroke(path(hist[3]), with: .color(.white.opacity(0.85)), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ヒストグラム")
        .accessibilityValue(spoken)
    }

    /// 読み上げ：暗い側・明るい側の端に寄っているか、白とびした色
    private var spoken: String {
        guard frame.histogram.count == 4 else { return "" }
        let bins = frame.histogram[3]
        let total = bins.reduce(0, +)
        guard total > 0 else { return "" }
        var parts: [String] = []
        if bins.suffix(4).reduce(0, +) / total > 0.05 { parts.append("白くとんだ所があります") }
        if bins.prefix(4).reduce(0, +) / total > 0.05 { parts.append("黒くつぶれた所があります") }
        let names = ["赤", "緑", "青"]
        let hit = frame.clipped.enumerated().filter { $0.element }.map { names[$0.offset] }
        if !hit.isEmpty { parts.append(hit.joined(separator: "・") + "が白とびしています") }
        return parts.isEmpty ? "端に寄っていません" : parts.joined(separator: "、")
    }
}

/// ウェーブフォーム（プレビューの右下）。緑の点の濃さが数。100・50・0 の線と数字（LP の drawWave と同じ）
struct WaveformScope: View {
    let image: CGImage
    let clipPercent: Double?

    var body: some View {
        ScopePanel {
            Canvas { ctx, size in
                let w = size.width, h = size.height, pad: CGFloat = 4
                for (f, label) in [(1.0, "100"), (0.5, "50"), (0.0, "0")] {
                    let y = (pad + (1 - CGFloat(f)) * (h - 2 * pad)).rounded() + 0.5
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: w, y: y))
                    ctx.stroke(p, with: .color(.white.opacity(0.16)), lineWidth: 1)
                    ctx.draw(Text(label).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.6)),
                             at: CGPoint(x: 3, y: f == 1 ? y + 2 : y - 2), anchor: f == 1 ? .topLeading : .bottomLeading)
                }
                var layer = ctx
                layer.blendMode = .plusLighter
                layer.draw(Image(decorative: image, scale: 1).resizable(), in: CGRect(x: 0, y: pad, width: w, height: h - 2 * pad))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ウェーブフォーム")
        .accessibilityValue(clipPercent.map { String(format: "白とび %.1f パーセント", $0) } ?? "")
    }
}

/// 白とびの縞（LP と同じ：斜めの白黒の縞がゆっくり流れる。動きを減らす設定では止まった縞）。
/// 縞を出す所は解析の画（白とびの所だけ不透明）で切り抜く。プレビューと同じ切り取りで重ねる
struct ZebraLayer: View {
    let mask: CGImage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                // 横に 9pt ごとの白と黒。1 秒に 0.6 周期ずつ流れる
                let period: CGFloat = 9
                let phase = CGFloat((t * 0.6).truncatingRemainder(dividingBy: 1)) * period
                var white = Path(), black = Path()
                var c = -size.height - 2 * period + phase
                var odd = false
                while c < size.width + period {
                    let half = period / 2
                    var band = Path()
                    band.move(to: CGPoint(x: c, y: 0))
                    band.addLine(to: CGPoint(x: c + half, y: 0))
                    band.addLine(to: CGPoint(x: c + half + size.height, y: size.height))
                    band.addLine(to: CGPoint(x: c + size.height, y: size.height))
                    band.closeSubpath()
                    if odd { black.addPath(band) } else { white.addPath(band) }
                    odd.toggle()
                    c += half
                }
                ctx.fill(white, with: .color(.white.opacity(0.8)))
                ctx.fill(black, with: .color(.black.opacity(0.8)))
            }
        }
        .mask {
            Image(decorative: mask, scale: 1)
                .resizable()
                .interpolation(.none)
                .aspectRatio(contentMode: .fill)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

/// 割り当てたボタン（プレビューの右端に縦に 3 つ。B4）：記号と短い名前の丸いボタン（幅 48）。オンは白地に黒。
/// 名前の全体は読み上げと長押しの「大きな内容の表示」で確かめられる
struct AssignButtonsColumn: View {
    let actions: [AssignAction]
    let isOn: (AssignAction) -> Bool
    let run: (AssignAction) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ForEach(Array(actions.enumerated()), id: \.offset) { i, a in
                if a != .none {
                    let on = isOn(a)
                    Button {
                        run(a)
                    } label: {
                        VStack(spacing: 1) {
                            Image(systemName: a.symbol)
                                .font(.system(size: 15, weight: .semibold))
                            Text(a.short)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(on ? Color.black : Theme.ink)
                        .rotatesWithDevice()
                        .frame(width: 48, height: 48)
                        .camGlass(RoundedRectangle(cornerRadius: 14), fill: on ? Theme.ink : nil, fallback: Theme.surf, interactive: true)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ボタン \(i + 1)、\(a.name)")
                    .accessibilityValue(on ? "オン" : "オフ")
                    .accessibilityShowsLargeContentViewer { Label(a.name, systemImage: a.symbol) }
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

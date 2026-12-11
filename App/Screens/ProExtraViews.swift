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

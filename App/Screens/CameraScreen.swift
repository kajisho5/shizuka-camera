import SwiftUI

/// S-01 カメラ（写真）。DESIGN.md の案 A「ファインダー」。
/// Phase 1 は写真だけ。ビデオ・書類・記録形式・縦横比・LUT は後のフェーズで足す（動かないボタンは出さない）。
struct CameraScreen: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    @State private var level = LevelMonitor()
    @State private var showSettings = false
    @State private var showViewer = false
    @State private var dimOpacity: Double = 0
    @State private var frameFlash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let previewHeight = width * 4 / 3
            VStack(spacing: 0) {
                topBar
                    .frame(height: 56)
                ZStack {
                    preview
                    overlays(size: CGSize(width: width, height: previewHeight))
                }
                .frame(width: width, height: previewHeight)
                .clipped()
                Spacer(minLength: 0)
                modeRow
                    .padding(.vertical, 10)
                bottomRow
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        // カメラ画面だけ常に暗くする（シートとビューアはシステムの外観に従う）
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .sheet(isPresented: $showSettings) {
            SettingsScreen(settings: settings)
        }
        .fullScreenCover(isPresented: $showViewer, onDismiss: {
            Task { await model.loadLatestThumbnail() }
        }) {
            ViewerScreen(library: model.library)
        }
        .onChange(of: model.flashCount) { _, _ in flash() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: Task { await model.start() }
            case .background: model.stop()
            default: break
            }
        }
        .onChange(of: settings.level, initial: true) { _, on in
            if on { level.start() } else { level.stop() }
        }
        .onChange(of: level.isLevel) { _, now in
            if now && settings.haptic { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    // MARK: - 上の行

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "speaker.slash.fill")
                Text("無音")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("無音で撮影します")
            Spacer()
            if model.permission != .denied {
                roundButton(symbol: "timer", on: settings.timer > 0,
                            label: "タイマー", value: settings.timer > 0 ? "\(settings.timer) 秒" : "オフ") {
                    settings.nextTimer()
                    model.show(notice: settings.timer > 0 ? "タイマー \(settings.timer) 秒" : "タイマー オフ")
                }
                if model.cam.torchAvailable {
                    roundButton(symbol: model.cam.torchOn ? "flashlight.on.fill" : "flashlight.off.fill", on: model.cam.torchOn,
                                label: "ライト", value: model.cam.torchOn ? "オン" : "オフ") {
                        model.toggleTorch()
                    }
                }
            }
            roundButton(symbol: "gearshape", on: false, label: "設定", value: nil) {
                showSettings = true
            }
        }
        .padding(.horizontal, 16)
    }

    private func roundButton(symbol: String, on: Bool, label: String, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(on ? Theme.ink : Theme.surf))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
    }

    // MARK: - プレビュー

    @ViewBuilder
    private var preview: some View {
        switch model.permission {
        case .denied:
            noPermission
        default:
            PreviewView(
                session: model.engine.session,
                onLayer: { model.engine.attach(previewLayer: $0) },
                onTap: { model.tap(at: $0, devicePoint: $1) },
                onLongPress: { model.longPress(at: $0, devicePoint: $1) },
                onVerticalDrag: { model.verticalDrag($0, ended: $1) },
                onPinch: { model.pinch($0, ended: $1) }
            )
            .background(Theme.surf)
        }
    }

    private var noPermission: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(Theme.dim)
                .accessibilityHidden(true)
            Text("カメラを使えません")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text("設定アプリで、しずかカメラに\nカメラの使用を許可してください。")
                .font(.subheadline)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
            Button("設定アプリを開く") { model.openSystemSettings() }
                .font(.body.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 28)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.ink))
                .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surf)
    }

    @ViewBuilder
    private func overlays(size: CGSize) -> some View {
        if model.permission == .allowed {
            ZStack {
                if settings.grid { GridLines().allowsHitTesting(false) }
                if settings.level && !level.flat {
                    LevelMark(angle: level.angle, isLevel: level.isLevel)
                        .position(x: size.width / 2, y: size.height / 2)
                        .allowsHitTesting(false)
                }
                if let p = model.focusPoint {
                    FocusBox(locked: model.cam.locked, bias: model.cam.exposureBias)
                        .position(p)
                        .id(model.focusStamp)
                        .allowsHitTesting(false)
                }
                VStack(spacing: 8) {
                    if model.cam.locked {
                        chip(Label("AE/AF ロック", systemImage: "lock.fill"))
                    }
                    if let n = model.notice {
                        chip(Text(n))
                    }
                    Spacer()
                    if model.cam.zoomPresets.count > 1 {
                        ZoomPill(presets: model.cam.zoomPresets, active: model.activePreset, current: model.cam.displayZoom) {
                            model.selectZoom($0)
                        }
                    }
                }
                .padding(.vertical, 12)
                if let c = model.countdown {
                    Text("\(c)")
                        .font(.system(size: 96, weight: .semibold, design: .default).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .shadow(color: .black.opacity(0.4), radius: 8)
                        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                        .accessibilityLabel("あと \(c) 秒")
                        .allowsHitTesting(false)
                }
                Color.black.opacity(dimOpacity).allowsHitTesting(false)
                if frameFlash {
                    Rectangle().strokeBorder(Theme.ink, lineWidth: 6).allowsHitTesting(false)
                }
            }
        }
    }

    private func chip<Content: View>(_ content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .background(Capsule().fill(Theme.pill))
    }

    /// 撮れたときの合図。視差効果を減らす設定では、暗くする代わりに枠を一瞬出す（design-spec §5）。
    private func flash() {
        if reduceMotion {
            frameFlash = true
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                frameFlash = false
            }
        } else {
            dimOpacity = 0.7
            withAnimation(.easeOut(duration: 0.25)) { dimOpacity = 0 }
        }
    }

    // MARK: - 下

    private var modeRow: some View {
        VStack(spacing: 4) {
            Text("写真")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Circle().fill(Theme.ink).frame(width: 4, height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("モード、写真")
    }

    private var bottomRow: some View {
        HStack {
            ThumbnailButton(image: model.thumbnail, busy: model.inFlight > 0) {
                showViewer = true
            }
            Spacer()
            ShutterButton(enabled: model.shutterEnabled, counting: model.countdown != nil) {
                model.shutterPressed()
            }
            Spacer()
            if model.permission == .allowed && model.cam.running {
                Button {
                    model.switchCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Theme.surf))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("カメラを切り替え")
                .accessibilityValue(model.cam.front ? "前面" : "背面")
            } else {
                Color.clear.frame(width: 48, height: 48)
            }
        }
    }
}

// MARK: - 部品

private struct GridLines: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for i in 1...2 {
                let x = size.width * CGFloat(i) / 3
                let y = size.height * CGFloat(i) / 3
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 0.75)
        }
        .accessibilityHidden(true)
    }
}

/// 水準器：左右の線と中央の点。水平のときは線を太く長くし、点を輪にする（色だけで伝えない）。
private struct LevelMark: View {
    let angle: Double
    let isLevel: Bool

    var body: some View {
        HStack(spacing: isLevel ? 6 : 14) {
            Rectangle().frame(width: isLevel ? 36 : 28, height: isLevel ? 2.5 : 1.5)
            Circle()
                .strokeBorder(Theme.ink, lineWidth: isLevel ? 2 : 0)
                .background(Circle().fill(isLevel ? Color.clear : Theme.ink))
                .frame(width: isLevel ? 10 : 4, height: isLevel ? 10 : 4)
            Rectangle().frame(width: isLevel ? 36 : 28, height: isLevel ? 2.5 : 1.5)
        }
        .foregroundStyle(Theme.ink.opacity(0.9))
        .rotationEffect(.degrees(isLevel ? 0 : -angle))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("水平")
        .accessibilityValue(isLevel ? "水平です" : String(format: "%.1f 度", angle))
    }
}

private struct FocusBox: View {
    let locked: Bool
    let bias: Float
    @State private var appear = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Theme.ink, lineWidth: 1.5)
                .frame(width: 76, height: 76)
                .scaleEffect(appear ? 1 : 1.25)
            if locked || bias != 0 {
                VStack(spacing: 2) {
                    Image(systemName: "sun.max.fill").font(.system(size: 13))
                    if bias != 0 {
                        Text(String(format: "%+.1f", bias)).font(.caption2.monospacedDigit())
                    }
                }
                .foregroundStyle(Theme.ink)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { appear = true } }
        .accessibilityHidden(true)
    }
}

private struct ZoomPill: View {
    let presets: [Double]
    let active: Double
    let current: Double
    let select: (Double) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { p in
                let on = p == active
                Button {
                    select(p)
                } label: {
                    Text(on ? "\(current.zoomLabel)×" : p.zoomLabel)
                        .font(.footnote.weight(on ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(on ? Theme.surf : Color.clear).frame(width: 36, height: 36))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("倍率 \(p.zoomLabel)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .background(Capsule().fill(Theme.pill))
    }
}

private struct ThumbnailButton: View {
    let image: UIImage?
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.surf)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink.opacity(0.85), lineWidth: 1.5))
            .overlay {
                if busy {
                    ProgressView().tint(Theme.ink)
                        .frame(width: 48, height: 48)
                        .background(Color.black.opacity(0.45).clipShape(RoundedRectangle(cornerRadius: 10)))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("写真")
        .accessibilityValue(busy ? "仕上げ中" : (image == nil ? "まだありません" : ""))
        .accessibilityHint("撮った写真を見る")
    }
}

private struct ShutterButton: View {
    let enabled: Bool
    let counting: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Theme.ink, lineWidth: 4).frame(width: 78, height: 78)
                Circle().fill(Theme.ink).frame(width: 64, height: 64)
                if counting {
                    RoundedRectangle(cornerRadius: 4).fill(Color.black).frame(width: 22, height: 22)
                }
            }
            .opacity(enabled || counting ? 1 : 0.4)
            .frame(width: 84, height: 84)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled && !counting)
        .accessibilityLabel(counting ? "タイマーを止める" : "シャッター")
    }
}

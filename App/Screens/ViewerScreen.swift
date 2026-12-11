import AVKit
import Photos
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// S-06 ビューア。アルバム「しずかカメラ」の写真とビデオを見返す・共有する・消す（F11）。
/// 初めて開くときに写真の読み書きの許可を求める（design-spec §2）。
struct ViewerScreen: View {
    let library: PhotoLibrary
    let host: HostActions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: PHAuthorizationStatus = .notDetermined
    @State private var assets: [PHAsset] = []
    @State private var selection: String?
    @State private var loaded = false
    @State private var shareItem: ShareFile?
    @State private var showInfo = false
    /// 写真の中の文字を目立たせる（F9）。長押しでの選択は、これがオフでも使える
    @State private var highlightText = false

    private var current: PHAsset? {
        assets.first { $0.localIdentifier == selection } ?? assets.first
    }

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel("カメラに戻る")
                    }
                    ToolbarItem(placement: .principal) {
                        if let a = current {
                            VStack(spacing: 0) {
                                Text(Self.dayText(a.creationDate)).font(.subheadline.weight(.semibold))
                                Text(Self.timeText(a)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
        }
        .task { await load() }
        // ほかのアプリ（写真アプリなど）で消された写真を一覧から外す（design-spec の S-06「写真が消されていた」）
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, loaded else { return }
            status = library.readWriteStatus
            reload()
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(isPresented: $showInfo) {
            if let a = current { InfoSheet(asset: a) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            Color.clear
        } else if host.locked && !(status == .authorized || status == .limited) {
            // ロック中は写真の許可を尋ねられない（F10）
            emptyState(title: "ロック中は写真を表示できません",
                       body: "撮った写真は保存されています。ロックを外してアプリを開くと見られます。",
                       button: "アプリを開く") {
                host.openApp?(.viewer)
            }
        } else if !(status == .authorized || status == .limited) {
            emptyState(title: "写真を表示する許可がありません",
                       body: "設定アプリで、しずかカメラに写真へのアクセスを許可してください。",
                       button: "設定アプリを開く") {
                host.openSystemSettings()
            }
        } else if assets.isEmpty {
            emptyState(title: host.locked ? "今回撮った写真はまだありません" : "まだ写真はありません",
                       body: host.locked ? "ロック中は、今回撮った写真とビデオだけがここに出ます。"
                                         : "撮った写真とビデオはここと、写真アプリの「しずかカメラ」に入ります。",
                       button: "カメラに戻る") { dismiss() }
        } else {
            VStack(spacing: 0) {
                TabView(selection: $selection) {
                    ForEach(assets, id: \.localIdentifier) { a in
                        Group {
                            if a.mediaType == .video {
                                AssetVideo(library: library, asset: a, active: a.localIdentifier == current?.localIdentifier)
                            } else {
                                AssetImage(library: library, asset: a, highlight: highlightText && a.localIdentifier == current?.localIdentifier)
                            }
                        }
                        .tag(Optional(a.localIdentifier))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                strip
                actionBar
            }
        }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(assets, id: \.localIdentifier) { a in
                        let on = a.localIdentifier == current?.localIdentifier
                        Button {
                            selection = a.localIdentifier
                        } label: {
                            AssetThumb(library: library, asset: a)
                                .frame(width: on ? 44 : 34, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .id(a.localIdentifier)
                        .accessibilityLabel(Self.dayText(a.creationDate) + " " + Self.clock(a.creationDate))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 52)
            .onChange(of: selection) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var actionBar: some View {
        HStack {
            toolButton("square.and.arrow.up", "共有") { Task { await share() } }
            toolButton("info.circle", "情報") { showInfo = true }
            if ImageAnalyzer.isSupported {
                Button {
                    highlightText.toggle()
                } label: {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 19))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(current?.mediaType != .image)
                .accessibilityLabel("文字を選ぶ")
                .accessibilityValue(highlightText ? "オン" : "オフ")
            }
            toolButton("trash", "削除") { Task { await deleteCurrent() } }
        }
        .padding(.horizontal, 8)
        .background(Capsule().fill(Color(.secondarySystemBackground)))
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
    }

    private func toolButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .accessibilityLabel(label)
    }

    private func emptyState(title: String, body: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text(body).font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            Button(button, action: action)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.top, 6)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 動き

    private func load() async {
        // ロック中は許可を尋ねず、今の許可のまま今回撮った分を見せる（F10）
        status = host.locked ? library.readWriteStatus : await library.requestReadWrite()
        reload()
        loaded = true
    }

    private func reload() {
        // 出していた写真が無くなったら、同じ位置の次の写真を出す
        let index = assets.firstIndex { $0.localIdentifier == selection } ?? 0
        assets = library.albumAssets()
        if selection == nil || !assets.contains(where: { $0.localIdentifier == selection }) {
            selection = assets.isEmpty ? nil : assets[min(index, assets.count - 1)].localIdentifier
        }
    }

    private func deleteCurrent() async {
        guard let a = current, let idx = assets.firstIndex(of: a) else { return }
        // システムの確認ダイアログが出る。消されたら一覧から外して次を出す
        // 確認のダイアログのあいだに一覧を読み直していることがある（上の scenePhase）ので、位置ではなく識別子で外す
        if await library.delete(a) {
            assets.removeAll { $0.localIdentifier == a.localIdentifier }
            selection = assets.isEmpty ? nil : assets[min(idx, assets.count - 1)].localIdentifier
        }
    }

    private func share() async {
        guard let a = current else { return }
        if a.mediaType == .video {
            if let url = await library.exportVideo(a) { shareItem = ShareFile(url: url) }
            return
        }
        guard let original = await library.originalData(for: a) else { return }
        // 拡張子は読めたデータの形式に合わせる（編集した写真は元のファイルが HEIF でも JPEG で届くことがある）
        let file = PHAssetResource.assetResources(for: a).first?.filename ?? "photo.heic"
        var url = FileManager.default.temporaryDirectory.appendingPathComponent(file)
        if let ext = original.uti.flatMap({ UTType($0)?.preferredFilenameExtension }) {
            url = url.deletingPathExtension().appendingPathExtension(ext)
        }
        do {
            try original.data.write(to: url, options: .atomic)
            shareItem = ShareFile(url: url)
        } catch {
            // 書き出せないときは共有しない（一時ファイルの容量不足など）
        }
    }

    static func dayText(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f.string(from: d)
    }

    static func clock(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "H:mm"
        return f.string(from: d)
    }

    static func timeText(_ a: PHAsset) -> String {
        if a.mediaType == .video {
            return "\(clock(a.creationDate))・ビデオ \(durationText(a.duration))"
        }
        return "\(clock(a.creationDate))・\(PhotoResolution.nominalMegapixels(width: a.pixelWidth, height: a.pixelHeight))MP"
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let t = Int(seconds.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

private struct ShareFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct AssetImage: View {
    let library: PhotoLibrary
    let asset: PHAsset
    var highlight = false
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                if ImageAnalyzer.isSupported {
                    LiveTextImage(image: image, highlight: highlight)
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else {
                Rectangle().fill(Color(.secondarySystemBackground))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("写真")
        .task(id: asset.localIdentifier) {
            // 画面いっぱいに出すのに足りる大きさ（3 倍の画面の 440×956pt）
            image = await library.displayImage(for: asset, size: CGSize(width: 1320, height: 2868))
        }
    }
}

/// ビデオ：自動で再生しない。中央の再生ボタンで再生し、標準の動画プレーヤーの部品で操作する（design-spec §2）
private struct AssetVideo: View {
    let library: PhotoLibrary
    let asset: PHAsset
    /// いま表示しているページか（ほかのページへ移ったら止める）
    let active: Bool
    @State private var poster: UIImage?
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else {
                if let poster {
                    Image(uiImage: poster).resizable().scaledToFit()
                } else {
                    Rectangle().fill(Color(.secondarySystemBackground))
                }
                Button {
                    Task { await play() }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(failed ? "再生できませんでした" : "再生")
                .disabled(failed)
            }
        }
        .task(id: asset.localIdentifier) {
            poster = await library.displayImage(for: asset, size: CGSize(width: 1320, height: 2868))
        }
        .onChange(of: active) { _, now in
            if !now { player?.pause() }
        }
        .onDisappear { player?.pause() }
    }

    private func play() async {
        guard let item = await library.playerItem(for: asset) else {
            failed = true
            return
        }
        let p = AVPlayer(playerItem: item)
        player = p
        p.play()
    }
}

/// 写真の中の文字を長押しで選んでコピーできる画像（F9、VisionKit の Live Text）。解析は端末の中だけで行う
private struct LiveTextImage: UIViewRepresentable {
    let image: UIImage
    let highlight: Bool

    func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView()
        v.contentMode = .scaleAspectFit
        v.isUserInteractionEnabled = true
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let interaction = ImageAnalysisInteraction()
        interaction.preferredInteractionTypes = .automatic
        v.addInteraction(interaction)
        context.coordinator.interaction = interaction
        return v
    }

    func updateUIView(_ v: UIImageView, context: Context) {
        let c = context.coordinator
        c.interaction?.selectableItemsHighlighted = highlight
        guard v.image !== image else { return }
        v.image = image
        c.interaction?.analysis = nil
        c.task?.cancel()
        c.task = Task { @MainActor in
            let config = ImageAnalyzer.Configuration([.text])
            let analysis = try? await c.analyzer.analyze(image, configuration: config)
            guard !Task.isCancelled else { return }
            c.interaction?.analysis = analysis
            c.interaction?.selectableItemsHighlighted = highlight
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        let analyzer = ImageAnalyzer()
        var interaction: ImageAnalysisInteraction?
        var task: Task<Void, Never>?
    }
}

private struct AssetThumb: View {
    let library: PhotoLibrary
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.secondarySystemBackground))
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: asset.localIdentifier) {
            image = await library.thumbnail(for: asset, size: CGSize(width: 120, height: 120))
        }
    }
}

private struct InfoSheet: View {
    let asset: PHAsset
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                LabeledContent("日時", value: ViewerScreen.dayText(asset.creationDate) + " " + ViewerScreen.clock(asset.creationDate))
                LabeledContent("寸法", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                if asset.mediaType == .video {
                    LabeledContent("長さ", value: ViewerScreen.durationText(asset.duration))
                }
                if let name = PHAssetResource.assetResources(for: asset).first?.filename {
                    LabeledContent("ファイル", value: name)
                }
            }
            .navigationTitle("情報")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("閉じる")
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

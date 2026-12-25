import AVKit
import Photos
import SwiftUI
import VisionKit

/// S-06 ビューア。アルバム「Sotto」の写真とビデオを見返す・共有する・消す（F11）。
/// 初めて開くときに写真の読み書きの許可を求める（design-spec §2）。
struct ViewerScreen: View {
    let library: PhotoLibrary
    let host: HostActions
    /// 仕上げ・保存の途中の写真とビデオの数。撮ってすぐ開いたときは、終わるたびに一覧へ足す
    let finishing: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: PHAuthorizationStatus = .notDetermined
    @State private var assets: [PHAsset] = []
    /// ここで消した写真（消す前に読み始めた一覧で戻ってこないように）
    @State private var deleted: Set<String> = []
    @State private var selection: String?
    @State private var loaded = false
    /// 一覧を読み始めた回数（先に読み始めた古い一覧が、あとから届いて上書きしないように）
    @State private var reads = 0
    @State private var shareItem: ShareFile?
    /// 共有のために一時フォルダに書き出したファイル（共有のシートを閉じたら消す）
    @State private var sharedFile: URL?
    @State private var showInfo = false
    /// 写真の中の文字を目立たせる（F9）。長押しでの選択は、これがオフでも使える
    @State private var highlightText = false
    /// 共有のために書き出しているあいだ（ビデオは数秒かかる）
    @State private var sharing = false
    /// 書き出せずに共有できなかった
    @State private var shareFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            Task { await reload() }
        }
        .onChange(of: finishing) { old, now in
            guard now < old, status == .authorized || status == .limited else { return }
            Task { await reload(follow: true) }
        }
        .sheet(item: $shareItem, onDismiss: removeSharedFile) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(isPresented: $showInfo) {
            if let a = current { InfoSheet(asset: a) }
        }
        .alert("共有できませんでした", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("この写真・ビデオを書き出せませんでした（iPhone にまだ読み込まれていない、空き容量が足りないなど）。写真アプリからも共有できます。")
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
                       body: "設定アプリで、Sotto に写真へのアクセスを許可してください。",
                       button: "設定アプリを開く") {
                host.openSystemSettings()
            }
        } else if assets.isEmpty, finishing > 0 {
            VStack(spacing: 14) {
                ProgressView()
                Text("撮ったものを保存しています")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if assets.isEmpty {
            emptyState(title: host.locked ? "今回撮った写真はまだありません" : "まだ写真はありません",
                       body: host.locked ? "ロック中は、今回撮った写真とビデオだけがここに出ます。"
                                         : "撮った写真とビデオはここと、写真アプリの「Sotto」に入ります。",
                       button: "カメラに戻る") { dismiss() }
        } else {
            // いま出している 1 枚は先に 1 回だけ探す（1 枚ごとに探すと、枚数の 2 乗の手間がかかる）
            let shown = current?.localIdentifier
            VStack(spacing: 0) {
                TabView(selection: $selection) {
                    ForEach(assets, id: \.localIdentifier) { a in
                        let active = a.localIdentifier == shown
                        Group {
                            if a.mediaType == .video {
                                AssetVideo(library: library, asset: a, active: active)
                            } else {
                                AssetImage(library: library, asset: a, active: active, highlight: highlightText && active)
                            }
                        }
                        .tag(Optional(a.localIdentifier))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                strip(shown: shown)
                actionBar
            }
        }
    }

    private func strip(shown: String?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                // 押せる幅はどれも 44pt（見た目の幅は選んでいないものが 34pt）。すき間は 44pt の枠の余りで取る
                LazyHStack(spacing: 2) {
                    if finishing > 0 {
                        // まだ一覧に無い写真・ビデオの場所（新しいものは左に入る）
                        ProgressView()
                            .frame(width: 34, height: 44)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color(.secondarySystemBackground)))
                            .frame(width: 44, height: 44)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("保存中、\(finishing) 件")
                    }
                    ForEach(assets, id: \.localIdentifier) { a in
                        let on = a.localIdentifier == shown
                        Button {
                            selection = a.localIdentifier
                        } label: {
                            AssetThumb(library: library, asset: a)
                                .frame(width: on ? 44 : 34, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                // ビデオの印（写真と見分けられるように。D7）
                                .overlay(alignment: .bottomLeading) {
                                    if a.mediaType == .video {
                                        Image(systemName: "video.fill")
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .shadow(color: .black.opacity(0.6), radius: 1)
                                            .padding(3)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(a.localIdentifier)
                        .accessibilityLabel((a.mediaType == .video ? "ビデオ、" : "写真、") + Self.dayText(a.creationDate) + " " + Self.clock(a.creationDate))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 52)
            .onChange(of: selection) { _, id in
                // 視差効果を減らす設定では動かさずに移る
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var actionBar: some View {
        HStack {
            // 書き出しのあいだは回る印にして、2 回押せないようにする
            Button {
                Task { await share() }
            } label: {
                ZStack {
                    Image(systemName: "square.and.arrow.up")
                        .font(.title3)
                        .opacity(sharing ? 0 : 1)
                    if sharing { ProgressView() }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(sharing)
            .accessibilityLabel("共有")
            .accessibilityValue(sharing ? "書き出し中" : "")
            toolButton("info.circle", "情報") { showInfo = true }
            if ImageAnalyzer.isSupported {
                Button {
                    highlightText.toggle()
                } label: {
                    Image(systemName: "text.viewfinder")
                        .font(.title3.weight(highlightText ? .bold : .regular))
                        .foregroundStyle(highlightText ? Color(.systemBackground) : Color.primary)
                        .padding(6)
                        .background(Circle().fill(highlightText ? Color.primary : Color.clear))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(current?.mediaType != .image)
                .accessibilityLabel("文字を選ぶ")
                // 押すたびにオン・オフが替わるボタン（U11）
                .accessibilityAddTraits(.isToggle)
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
                .font(.title3)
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
        await reload()
    }

    /// follow：いちばん新しい 1 枚を見ているなら、新しく入った 1 枚へ移る（撮ってすぐ開いたとき）
    private func reload(follow: Bool = false) async {
        reads += 1
        let mine = reads
        // 枚数が多いと並べるのに時間がかかるので、開く動きを止めないように別のスレッドで読む
        let library = library
        let list = await Task.detached(priority: .userInitiated) { library.albumAssets() }.value
        guard mine == reads else { return }
        let atNewest = selection == assets.first?.localIdentifier
        // 出していた写真が無くなったら、同じ位置の次の写真を出す
        let index = assets.firstIndex { $0.localIdentifier == selection } ?? 0
        assets = deleted.isEmpty ? list : list.filter { !deleted.contains($0.localIdentifier) }
        if follow && atNewest {
            selection = assets.first?.localIdentifier
        } else if selection == nil || !assets.contains(where: { $0.localIdentifier == selection }) {
            selection = assets.isEmpty ? nil : assets[min(index, assets.count - 1)].localIdentifier
        }
        loaded = true
    }

    private func deleteCurrent() async {
        guard let a = current, let idx = assets.firstIndex(of: a) else { return }
        // システムの確認ダイアログが出る。消されたら一覧から外して次を出す
        // 確認のダイアログのあいだに一覧を読み直していることがある（上の scenePhase）ので、位置ではなく識別子で外す
        if await library.delete(a) {
            deleted.insert(a.localIdentifier)
            assets.removeAll { $0.localIdentifier == a.localIdentifier }
            selection = assets.isEmpty ? nil : assets[min(idx, assets.count - 1)].localIdentifier
        }
    }

    private func share() async {
        guard let a = current, !sharing else { return }
        sharing = true
        defer { sharing = false }
        // 書き出せないときは共有せずに知らせる（iPhone に読み込まれていない・容量不足など）
        guard let url = await (a.mediaType == .video ? library.exportVideo(a) : library.exportPhoto(a)) else {
            shareFailed = true
            return
        }
        sharedFile = url
        shareItem = ShareFile(url: url)
    }

    /// 共有のシートを閉じたら、書き出した控えを消す（写真アプリに元があるので、残しておく理由がない）
    private func removeSharedFile() {
        guard let url = sharedFile else { return }
        sharedFile = nil
        try? FileManager.default.removeItem(at: url)
    }

    static func dayText(_ d: Date?) -> String { d.map(dayFormat.string(from:)) ?? "" }

    static func clock(_ d: Date?) -> String { d.map(clockFormat.string(from:)) ?? "" }

    // 作るのが重いので、写真ごとに作らずに使い回す
    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f
    }()
    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "H:mm"
        return f
    }()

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
    /// いま表示しているページか（ほかのページへ移ったら等倍に戻し、細かい画像を手放す）
    let active: Bool
    var highlight = false
    /// 画面の大きさの画像
    @State private var image: UIImage?
    /// 拡大したときに読む細かい画像（ページを離れたら手放す）
    @State private var detail: UIImage?
    /// 拡大したので細かい画像を読んだか（2 回読まないため）
    @State private var detailed = false
    /// 元の写真が iPhone に無い（iCloud にある）ので、残っている小さな画像を出している
    @State private var rough = false
    @State private var zoomControl = ZoomControl()

    /// 画面いっぱいに出すのに足りる大きさ（3 倍の画面の 440×956pt）
    private static let screenSize = CGSize(width: 1320, height: 2868)

    var body: some View {
        ZStack {
            if let shown = detail ?? image {
                // 2 本指で広げる・2 回たたくで拡大できる（2026-12-12、利用者の依頼「プレビューで画面拡大」）
                ZoomableImage(image: shown, active: active, highlight: highlight, liveText: ImageAnalyzer.isSupported,
                              control: zoomControl) { zoomed in
                    guard zoomed, !detailed else { return }
                    detailed = true
                    Task { await loadDetail() }
                }
            } else {
                Rectangle().fill(Color(.secondarySystemBackground))
            }
        }
        .overlay(alignment: .bottom) {
            if rough {
                Text("元の写真は、この iPhone に読み込まれていません。写真アプリで開くと読み込まれます")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.7)))
                    .padding(16)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(rough ? "写真。元の写真は、この iPhone に読み込まれていません" : "写真")
        .accessibilityHint("2 本指で広げると拡大します")
        // VoiceOver の拡大・縮小（2 倍ずつ）
        .accessibilityZoomAction { action in
            zoomControl.step(zoomIn: action.direction == .zoomIn)
        }
        .task(id: asset.localIdentifier) {
            detailed = false
            detail = nil
            await load()
        }
        .onChange(of: active) { _, now in
            guard now else {
                // 離れたページは等倍に戻る（ZoomableImage）ので、細かい画像も手放す（48MP を何枚も持つとメモリを使いすぎる）
                detailed = false
                detail = nil
                return
            }
            // めくっているあいだに読むのをやめていたら、見えたところで読む
            if image == nil { Task { await load() } }
        }
    }

    private func load() async {
        if let full = await library.displayImage(for: asset, size: Self.screenSize) {
            image = full
            rough = false
            return
        }
        guard !Task.isCancelled else { return }
        let small = await library.roughImage(for: asset, size: Self.screenSize)
        guard !Task.isCancelled else { return }
        image = small
        rough = true
    }

    /// 拡大したときだけ、細かい画像を読み直す。長い辺は 6000 まで（48MP をそのまま開くとメモリを使いすぎるため）
    private func loadDetail() async {
        let w = Double(asset.pixelWidth), h = Double(asset.pixelHeight)
        guard w > 0, h > 0 else { return }
        let scale = min(1, 6000 / max(w, h))
        guard let big = await library.displayImage(for: asset, size: CGSize(width: w * scale, height: h * scale)) else {
            // 読めなかった：次に拡大したときに、もう一度試す
            detailed = false
            return
        }
        // 読んでいるあいだにページを離れたら使わない
        guard detailed else { return }
        detail = big
    }
}

/// SwiftUI の側（VoiceOver の拡大・縮小）から、拡大できる写真の倍率を動かす
@MainActor
private final class ZoomControl {
    weak var scrollView: UIScrollView?

    func step(zoomIn: Bool) {
        guard let sv = scrollView else { return }
        let next = zoomIn ? min(sv.zoomScale * 2, sv.maximumZoomScale) : max(sv.zoomScale / 2, sv.minimumZoomScale)
        sv.setZoomScale(next, animated: true)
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
    /// 再生を押して、読み終わるのを待っている（待つあいだにほかのページへ移ったら再生しない）
    @State private var wantsPlay = false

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
                .accessibilityLabel(failed ? "再生できませんでした。もう一度再生" : "再生")
                if failed {
                    Text("再生できませんでした。押すともう一度試します")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.7)))
                        .offset(y: 64)
                        .accessibilityHidden(true)
                }
            }
        }
        .task(id: asset.localIdentifier) {
            await loadPoster()
        }
        .onChange(of: active) { _, now in
            if !now { pause() } else if poster == nil { Task { await loadPoster() } }
        }
        .onDisappear { pause() }
    }

    private func loadPoster() async {
        let size = CGSize(width: 1320, height: 2868)
        var found = await library.displayImage(for: asset, size: size)
        if found == nil, !Task.isCancelled { found = await library.roughImage(for: asset, size: size) }
        if let found { poster = found }
    }

    private func pause() {
        wantsPlay = false
        player?.pause()
    }

    private func play() async {
        wantsPlay = true
        let item = await library.playerItem(for: asset)
        guard wantsPlay else { return }
        wantsPlay = false
        guard let item else {
            failed = true
            return
        }
        failed = false
        let p = AVPlayer(playerItem: item)
        player = p
        p.play()
    }
}

/// 大きさが決まったとき（回転を含む）に知らせるスクロールビュー
private final class LayoutScrollView: UIScrollView {
    var onLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// 拡大できる写真。2 本指で広げる（1〜8 倍）、2 回たたくとその場所を 3 倍に（もう一度で戻す）。
/// 写真の中の文字は長押しで選んでコピーできる（F9、VisionKit の Live Text。解析は端末の中だけ）。
/// 等倍のあいだは横のスクロールを止めて、ビューアの左右のめくりに任せる
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    /// いま表示しているページか（離れたら等倍に戻す）
    let active: Bool
    let highlight: Bool
    let liveText: Bool
    let control: ZoomControl
    /// 拡大した（true）・等倍に戻った（false）
    let onZoom: (Bool) -> Void

    func makeUIView(context: Context) -> LayoutScrollView {
        let sv = LayoutScrollView()
        sv.onLayout = { [weak c = context.coordinator] in c?.layout() }
        sv.minimumZoomScale = 1
        sv.maximumZoomScale = 8
        sv.showsHorizontalScrollIndicator = false
        sv.showsVerticalScrollIndicator = false
        sv.contentInsetAdjustmentBehavior = .never
        sv.isScrollEnabled = false
        sv.delegate = context.coordinator
        let v = UIImageView()
        v.contentMode = .scaleAspectFit
        v.isUserInteractionEnabled = true
        sv.addSubview(v)
        context.coordinator.imageView = v
        context.coordinator.scrollView = sv
        control.scrollView = sv
        if liveText {
            let interaction = ImageAnalysisInteraction()
            interaction.preferredInteractionTypes = .automatic
            v.addInteraction(interaction)
            context.coordinator.interaction = interaction
        }
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        sv.addGestureRecognizer(doubleTap)
        return sv
    }

    func updateUIView(_ sv: LayoutScrollView, context: Context) {
        let c = context.coordinator
        c.onZoom = onZoom
        c.layout()
        c.highlight = highlight
        c.interaction?.selectableItemsHighlighted = highlight
        // 離れたページは等倍に戻す（戻ってきたときに拡大したまま・横に動かせないままにしない）
        if !active, sv.zoomScale != 1 { sv.setZoomScale(1, animated: false) }
        if let v = c.imageView, v.image !== image {
            // 細かい画像に替えるときは、いまの拡大のまま差し替える（見え方は同じ縦横比）
            v.image = image
            // 拡大したまま画面の大きさの画像に替わったときは、細かい画像をもう一度頼む（画面の更新の外で）
            if sv.zoomScale > 1.01 {
                Task { @MainActor in c.onZoom(true) }
            }
            c.forgetText()
        }
        if liveText { c.readText(image, active: active) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let analyzer = ImageAnalyzer()
        var interaction: ImageAnalysisInteraction?
        /// 写真の中の文字を調べているところ（調べ終えたあとも残す。もう一度調べないため）
        private var task: Task<Void, Never>?
        private var textDone = false
        /// 文字を目立たせるか（analysis を外すと interaction の値は false に戻るので、こちらで覚えておく）
        var highlight = false
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        var onZoom: (Bool) -> Void = { _ in }
        private var lastBounds: CGSize = .zero

        /// 画像が替わったので、前の画像で調べた文字を捨てる
        func forgetText() {
            task?.cancel()
            task = nil
            textDone = false
            interaction?.analysis = nil
        }

        /// 写真の中の文字を調べる。重いので、いま見ている写真だけを、めくり終わってから調べる（通り過ぎた写真は調べない）
        func readText(_ image: UIImage, active: Bool) {
            guard active else {
                if !textDone {
                    task?.cancel()
                    task = nil
                }
                return
            }
            guard task == nil else { return }
            task = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                let analysis = try? await self.analyzer.analyze(image, configuration: ImageAnalyzer.Configuration([.text]))
                guard !Task.isCancelled else { return }
                self.textDone = true
                self.interaction?.analysis = analysis
                self.interaction?.selectableItemsHighlighted = self.highlight
            }
        }

        /// 等倍のとき、画像の枠を画面いっぱいにそろえる（向きや大きさが変わったときも）
        func layout() {
            guard let sv = scrollView, let v = imageView else { return }
            let size = sv.bounds.size
            guard size != lastBounds, size.width > 0 else { return }
            lastBounds = size
            sv.setZoomScale(1, animated: false)
            v.frame = CGRect(origin: .zero, size: size)
            sv.contentSize = size
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let zoomed = scrollView.zoomScale > 1.01
            if scrollView.isScrollEnabled != zoomed {
                scrollView.isScrollEnabled = zoomed
                onZoom(zoomed)
            }
        }

        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard let sv = scrollView, let v = imageView else { return }
            if sv.zoomScale > 1.01 {
                sv.setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: v)
                let w = sv.bounds.width / 3, h = sv.bounds.height / 3
                sv.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
            }
        }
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
            if let found = await library.thumbnail(for: asset, size: CGSize(width: 120, height: 120)) { image = found }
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
                LabeledContent(asset.mediaType == .video ? "解像度" : "画像サイズ", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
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

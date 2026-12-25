import CoreImage
import SwiftUI

/// S-05e ページを直す（F67）。S-05 のページを押して開く。
/// 「四隅」：撮ったままの写真の上で紙の四隅を動かす（拡大鏡つき。ボタンでも動かせる）。
/// 「向きと仕上げ」：90° ずつ回し、仕上げ（元の色・くっきり・グレー・白黒・写真）を選ぶ。
/// 直しは元の写真から毎回作り直す（何度直しても画質が落ちない）。完了で当て、写真アプリには新しい 1 枚として保存する。
struct DocumentEditScreen: View {
    let doc: DocumentSession
    let pageID: UUID
    /// 撮り直す（カメラに戻る）
    let retake: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Stage: Hashable { case corners, finish }

    @State private var stage: Stage = .corners
    @State private var edit: DocEdit
    /// 縮小した元の写真（向きを当てたもの）
    @State private var proxy: UIImage?
    @State private var proxyCI: CIImage?
    @State private var loadFailed = false
    /// 「向きと仕上げ」の見本
    @State private var preview: UIImage?
    /// ボタンで動かす角（0 左上・1 右上・2 右下・3 左下）
    @State private var selected = 0
    /// 指で動かしている角と、動かし始めた位置（画面の点）
    @State private var dragging: Int?
    @State private var dragStart: CGPoint?
    @State private var confirmDelete = false
    @State private var confirmCancel = false
    @State private var appliedToAll = false

    /// ボタン・VoiceOver で 1 回に動かす量（写真の幅・高さの割合）
    private static let step = 0.005
    private static let cornerNames = ["左上", "右上", "右下", "左下"]

    init(doc: DocumentSession, pageID: UUID, retake: @escaping () -> Void) {
        self.doc = doc
        self.pageID = pageID
        self.retake = retake
        _edit = State(initialValue: doc.pages.first { $0.id == pageID }?.edit ?? DocEdit())
    }

    private var page: DocPage? { doc.pages.first { $0.id == pageID } }
    private var index: Int? { doc.pages.firstIndex { $0.id == pageID } }
    private var quad: DocQuad { edit.quad ?? DocEdit.whole }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("直すところ", selection: $stage) {
                    Text("四隅").tag(Stage.corners)
                    Text("向きと仕上げ").tag(Stage.finish)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                Group {
                    if loadFailed {
                        Text("写真を読み込めませんでした")
                            .foregroundStyle(Theme.dim)
                    } else if stage == .corners {
                        cornersView
                    } else {
                        finishView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                ScrollView {
                    Group {
                        if stage == .corners { cornerControls } else { finishControls }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: typeSize.isAccessibilitySize ? 320 : 220)
            }
            .background(Theme.ground)
            .navigationTitle(index.map { "\($0 + 1) ページ目を直す" } ?? "ページを直す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // 四隅・向き・仕上げを変えていたら、捨ててよいかを確かめる（変えていなければすぐ閉じる）
                    Button("キャンセル") {
                        if let page, page.edit != edit || appliedToAll { confirmCancel = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            applyToOthers()
                            retake()
                        } label: {
                            Label("撮り直す", systemImage: "camera")
                        }
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("このページを削除", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("このページの操作")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完了") { done() }
                        .fontWeight(.semibold)
                        .disabled(page == nil || loadFailed)
                }
            }
            .confirmationDialog("このページをまとめから削除しますか", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("削除", role: .destructive) {
                    doc.remove(pageID)
                    applyToOthers()
                    dismiss()
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("写真アプリに保存した写真は削除しません。")
            }
            .confirmationDialog("変更を捨てますか", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("変更を捨てる", role: .destructive) { dismiss() }
                Button("直しを続ける", role: .cancel) {}
            } message: {
                Text(appliedToAll ? "このページも、ほかのページも、開く前のままになります。" : "このページは開く前のままになります。")
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
        .task(id: PreviewKey(edit: edit, finish: stage == .finish, loaded: proxyCI != nil)) {
            await renderPreview()
        }
    }

    // MARK: - 四隅

    private var cornersView: some View {
        GeometryReader { geo in
            if let proxy {
                let fit = fitSize(proxy.size, in: CGSize(width: geo.size.width - 40, height: geo.size.height - 40))
                let pts = quad.corners.map { CGPoint(x: $0.x * fit.width, y: (1 - $0.y) * fit.height) }
                ZStack(alignment: .topLeading) {
                    Image(uiImage: proxy)
                        .resizable()
                        .frame(width: fit.width, height: fit.height)
                        .accessibilityLabel("撮ったままの写真。四隅の印で紙の範囲を決めます")
                    Path { p in
                        p.addLines(pts)
                        p.closeSubpath()
                    }
                    .fill(Theme.ink.opacity(0.12))
                    .accessibilityHidden(true)
                    Path { p in
                        p.addLines(pts)
                        p.closeSubpath()
                    }
                    .stroke(Theme.ink, lineWidth: 2)
                    .accessibilityHidden(true)
                    ForEach(0..<4, id: \.self) { i in
                        handle(i, at: pts[i], size: fit)
                    }
                    if let d = dragging {
                        loupe(proxy, point: pts[d], size: fit)
                    }
                }
                .frame(width: fit.width, height: fit.height)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            } else if !loadFailed {
                ProgressView()
                    .tint(Theme.ink)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
    }

    /// 角の印（44pt の当たり。指で動かすほか、VoiceOver の操作とボタンでも動かせる）
    private func handle(_ i: Int, at p: CGPoint, size: CGSize) -> some View {
        Circle()
            .fill(selected == i ? Theme.ink.opacity(0.45) : Color.black.opacity(0.3))
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5))
            .frame(width: 28, height: 28)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        if dragging != i {
                            dragging = i
                            dragStart = p
                            selected = i
                        }
                        let start = dragStart ?? p
                        let x = min(max(start.x + v.translation.width, 0), size.width)
                        let y = min(max(start.y + v.translation.height, 0), size.height)
                        setCorner(i, CGPoint(x: x / size.width, y: 1 - y / size.height))
                    }
                    .onEnded { _ in
                        dragging = nil
                        dragStart = nil
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("\(Self.cornerNames[i])の角")
            .accessibilityValue("横 \(Int((quad.corners[i].x * 100).rounded())) パーセント、縦 \(Int(((1 - quad.corners[i].y) * 100).rounded())) パーセント")
            .accessibilityActions {
                Button("上へ") { nudge(i, dx: 0, dy: Self.step) }
                Button("下へ") { nudge(i, dx: 0, dy: -Self.step) }
                Button("左へ") { nudge(i, dx: -Self.step, dy: 0) }
                Button("右へ") { nudge(i, dx: Self.step, dy: 0) }
            }
            .position(p)
    }

    /// 拡大鏡：指で隠れる角のまわりを大きく見せる。指と反対の上の隅に出す（上の端に近いときは下に）
    private func loupe(_ image: UIImage, point p: CGPoint, size: CGSize) -> some View {
        let d: CGFloat = 120
        let z: CGFloat = 2.5
        let x = p.x < size.width / 2 ? size.width - d / 2 - 4 : d / 2 + 4
        let y = p.y < d + 24 ? size.height - d / 2 - 4 : d / 2 + 4
        return Image(uiImage: image)
            .resizable()
            .frame(width: size.width * z, height: size.height * z)
            .offset(x: d / 2 - p.x * z, y: d / 2 - p.y * z)
            .frame(width: d, height: d, alignment: .topLeading)
            .clipShape(Circle())
            .overlay {
                ZStack {
                    Rectangle().fill(Theme.ink).frame(width: 1, height: 22)
                    Rectangle().fill(Theme.ink).frame(width: 22, height: 1)
                }
                .shadow(color: .black, radius: 1)
            }
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
            .shadow(color: .black.opacity(0.5), radius: 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .position(x: x, y: y)
    }

    private var cornerControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("角の印を指で動かすか、角を選んで矢印で少しずつ動かします。")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Picker("動かす角", selection: $selected) {
                ForEach(0..<4, id: \.self) { i in
                    Text(Self.cornerNames[i]).tag(i)
                }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                arrow("arrow.left", "左へ") { nudge(selected, dx: -Self.step, dy: 0) }
                arrow("arrow.up", "上へ") { nudge(selected, dx: 0, dy: Self.step) }
                arrow("arrow.down", "下へ") { nudge(selected, dx: 0, dy: -Self.step) }
                arrow("arrow.right", "右へ") { nudge(selected, dx: Self.step, dy: 0) }
            }
            .frame(maxWidth: .infinity)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { resetButtons }
                VStack(alignment: .leading, spacing: 10) { resetButtons }
            }
        }
    }

    @ViewBuilder
    private var resetButtons: some View {
        pill("検出した四隅に戻す", systemImage: "viewfinder") {
            edit.quad = page?.detected
        }
        .disabled(page?.detected == nil || edit.quad == page?.detected)
        pill("写真全体", systemImage: "rectangle.dashed") {
            edit.quad = DocEdit.whole
        }
        .disabled(edit.quad == DocEdit.whole)
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 48, height: 44)
                .camGlass(Capsule())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel("\(Self.cornerNames[selected])の角を\(label)")
    }

    private func pill(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .camGlass(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func setCorner(_ i: Int, _ p: CGPoint) {
        var q = quad
        switch i {
        case 0: q.topLeft = p
        case 1: q.topRight = p
        case 2: q.bottomRight = p
        default: q.bottomLeft = p
        }
        edit.quad = q
    }

    private func nudge(_ i: Int, dx: Double, dy: Double) {
        selected = i
        let c = quad.corners[i]
        setCorner(i, CGPoint(x: min(max(c.x + dx, 0), 1), y: min(max(c.y + dy, 0), 1)))
    }

    // MARK: - 向きと仕上げ

    private var finishView: some View {
        ZStack {
            if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .padding(20)
                    .accessibilityLabel("仕上げの見本、\(edit.filter.title)")
            } else if !loadFailed {
                ProgressView().tint(Theme.ink)
            }
        }
    }

    private var finishControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                pill("左に回す", systemImage: "rotate.left") { edit.turns = (edit.turns + 3) % 4 }
                pill("右に回す", systemImage: "rotate.right") { edit.turns = (edit.turns + 1) % 4 }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DocFilter.allCases) { f in
                        let on = edit.filter == f
                        Button {
                            edit.filter = f
                            appliedToAll = false
                        } label: {
                            Text(f.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(on ? Color.black : Theme.ink)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .camGlass(Capsule(), fill: on ? Theme.ink : nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(f.title)
                        .accessibilityHint(f.detail)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            Button(appliedToAll ? "「完了」ですべてのページに当てます" : "この仕上げをすべてのページに当てる") {
                // 当てるのは「完了」を押したとき（キャンセルで元のままに戻れるように）
                appliedToAll = true
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .disabled(appliedToAll)
            .accessibilityHint("これから撮るページにも当てます")
            Text("直したページは、写真アプリに新しい写真として保存します。撮ったときの写真は消しません。")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 動き

    private func load() async {
        guard proxy == nil, let data = page?.original else { return }
        let cg = await Task.detached(priority: .userInitiated) { DocRender.proxy(data, maxPixel: 2400) }.value
        guard let cg else {
            loadFailed = true
            return
        }
        proxy = UIImage(cgImage: cg)
        proxyCI = CIImage(cgImage: cg)
    }

    private func renderPreview() async {
        guard stage == .finish, let source = proxyCI else { return }
        let e = edit
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let out = DocRender.process(source, edit: e)
            guard let cg = DocRender.context.createCGImage(out, from: out.extent) else { return nil }
            return UIImage(cgImage: cg)
        }.value
        guard !Task.isCancelled else { return }
        preview = image
    }

    private func done() {
        let e = edit
        let id = pageID
        let session = doc
        let all = appliedToAll
        // これから撮るページの分は先に決める（ページを直しているあいだに撮った分にも当たるように）
        if all { session.filterForNew = e.filter }
        Task {
            await session.apply(e, to: id)
            if all { await session.applyFilterToAll(e.filter) }
        }
        dismiss()
    }

    /// 「すべてのページに当てる」を押したあとで、このページを撮り直す・消すとき：ほかのページと、これから撮るページには当てる
    private func applyToOthers() {
        guard appliedToAll else { return }
        let session = doc
        let filter = edit.filter
        let id = pageID
        session.filterForNew = filter
        Task { await session.applyFilterToAll(filter, except: id) }
    }

    private func fitSize(_ image: CGSize, in box: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let s = min(box.width / image.width, box.height / image.height)
        return CGSize(width: image.width * s, height: image.height * s)
    }
}

private struct PreviewKey: Equatable {
    let edit: DocEdit
    let finish: Bool
    let loaded: Bool
}

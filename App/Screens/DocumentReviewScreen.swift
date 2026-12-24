import SwiftUI

/// S-05 書類のまとめ。撮った順のページを確かめ、並べ替え・削除して、1 つの PDF にして共有する（F7）。
/// 主な操作は「PDF にして共有」の 1 つ。共有か保存が終わっても閉じず、閉じるで終える（design-spec §2）。
struct DocumentReviewScreen: View {
    @Bindable var doc: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing = false
    @State private var confirmDiscard = false
    @State private var making = false
    @State private var shareURL: URL?
    /// 共有のために一時フォルダに書き出した PDF（共有のシートを閉じたら消す）
    @State private var sharedPDF: URL?
    @State private var failed = false
    /// PDF を作れなかった理由（画面に出す文）
    @State private var failedText = "空き容量を確かめてください。"
    /// 直しているページ（F67）
    @State private var editingPage: EditTarget?
    /// 直す画面で「撮り直す」を選んだ（閉じきったらカメラに戻る）
    @State private var leaveForRetake = false

    private var dayText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private var title: String { "\(dayText) の書類" }

    var body: some View {
        NavigationStack {
            Group {
                if editing {
                    editList
                } else {
                    grid
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !editing { bottomBar }
            }
            .navigationTitle("書類 \(doc.pages.count) ページ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        close()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                    .accessibilityHint("PDF にしていないページがあれば、続けて撮るか削除するかを選びます")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "完了" : "編集") {
                        withAnimation { editing.toggle() }
                    }
                    .disabled(doc.pages.isEmpty)
                }
            }
            .confirmationDialog("PDF にしていないページがあります", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("カメラに戻って続けて撮る") { dismiss() }
                Button("すべてのページを削除", role: .destructive) { finish() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text(doc.pages.allSatisfy(\.saved)
                     ? "続けて撮るときは、ページはこのまま残ります。削除しても、撮ったページは写真アプリに残ります。"
                     : "続けて撮るときは、ページはこのまま残ります。削除すると、写真アプリに保存できなかったページは残りません。")
            }
            .alert(doc.problem ?? "", isPresented: Binding(get: { doc.problem != nil }, set: { if !$0 { doc.problem = nil } })) {
                Button("OK", role: .cancel) { doc.problem = nil }
            }
            .alert("PDF を作れませんでした", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failedText)
            }
            // 共有のシートを閉じたら、一時フォルダに書き出した PDF を消す（ビューアの共有と同じ）
            .sheet(item: Binding(get: { shareURL.map { ShareTarget(url: $0) } }, set: { shareURL = $0?.url }),
                   onDismiss: removeSharedPDF) { target in
                // 共有・保存まで終えたときだけ「PDF にした」とみなす（やめたときに、✕ で確認なしに消えないように）
                ActivitySheet(items: [target.url]) { doc.exported = true }
            }
            .fullScreenCover(item: $editingPage, onDismiss: {
                // 撮り直し：直す画面を閉じきってからカメラに戻る（次に撮った 1 枚をそのページと入れ替える）
                if leaveForRetake {
                    leaveForRetake = false
                    dismiss()
                }
            }) { target in
                DocumentEditScreen(doc: doc, pageID: target.id, retake: {
                    doc.retakeID = target.id
                    leaveForRetake = true
                    editingPage = nil
                })
            }
        }
    }

    // MARK: - ページの一覧

    private var columns: [GridItem] {
        // 大きな文字では 1 列にする（design-spec §5）
        let count = typeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: count)
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.title2.weight(.bold))
                Text("撮った順に並んでいます。ページを押すと四隅・向き・仕上げを直せます。「編集」で並べ替え・削除ができます。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.top, 8)
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(doc.pages.enumerated()), id: \.element.id) { i, page in
                    Button {
                        editingPage = EditTarget(id: page.id)
                    } label: {
                        VStack(spacing: 6) {
                            Image(uiImage: page.image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.15)))
                            Text("\(i + 1)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(i + 1) ページ目")
                    .accessibilityHint("四隅・向き・仕上げを直します")
                    .accessibilityAddTraits(.isButton)
                }
                Button {
                    dismiss()
                } label: {
                    Label("ページを足す", systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Theme.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        )
                }
                .accessibilityHint("カメラに戻って続けて撮ります")
            }
            .padding()
        }
    }

    /// 編集：並べ替えのつまみと削除の印（長押しのドラッグだけにしない。design-spec §2）
    private var editList: some View {
        List {
            ForEach(Array(doc.pages.enumerated()), id: \.element.id) { i, page in
                HStack(spacing: 12) {
                    Image(uiImage: page.image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 60)
                    Text("\(i + 1) ページ目")
                }
                .accessibilityElement(children: .combine)
                .accessibilityActions {
                    // 並べ替えたら、前に作った PDF とは順番が変わるので作り直す（onMove と同じ）
                    if i > 0 {
                        Button("前へ移動") {
                            doc.pages.move(fromOffsets: IndexSet(integer: i), toOffset: i - 1)
                            doc.exported = false
                        }
                    }
                    if i < doc.pages.count - 1 {
                        Button("後ろへ移動") {
                            doc.pages.move(fromOffsets: IndexSet(integer: i), toOffset: i + 2)
                            doc.exported = false
                        }
                    }
                }
            }
            .onMove { from, to in
                doc.pages.move(fromOffsets: from, toOffset: to)
                doc.exported = false
            }
            .onDelete { set in
                // 撮り直すつもりだったページなら、その印も消す（残すと、次から 1 枚ごとに「撮り直し中」になって撮れない）
                for id in set.map({ doc.pages[$0].id }) { doc.remove(id) }
                if doc.pages.isEmpty { editing = false }
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            // 保存できたページだけを数える（写真の許可が無いときなどに「保存しています」と出さない）
            if doc.processing > 0 {
                Text("仕上げ中のページがあります")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            } else if doc.exported {
                // 共有のあとも画面は閉じないので、PDF にできたことを残す（閉じるときに確認が出ない理由にもなる）
                Label("PDF にしました", systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            } else if savedCount > 0 {
                Text("写真アプリにも \(savedCount) 枚を保存しています")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            // 文字を検索できる PDF（F67）。端末の中で文字を読む（通信しない）
            Toggle("文字を検索できる PDF にする", isOn: $doc.searchable)
                .font(.subheadline)
                .disabled(making)
            Button {
                Task { await makePDF() }
            } label: {
                ZStack {
                    Text("PDF にして共有").opacity(making ? 0 : 1)
                    if making { ProgressView().tint(.white) }
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            // 撮っている・仕上げているページがあるあいだは作らない（そのページが PDF から抜けるため）
            .disabled(doc.pages.isEmpty || making || doc.processing > 0)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var savedCount: Int { doc.pages.filter(\.saved).count }

    // MARK: - 動き

    private func makePDF() async {
        making = true
        defer { making = false }
        let pages = doc.pages.map(\.jpeg)
        let name = title
        let searchable = doc.searchable
        do {
            let url = try await Task.detached(priority: .userInitiated) {
                try DocumentSession.makePDF(pages, name: name, searchable: searchable)
            }.value
            sharedPDF = url
            shareURL = url
        } catch {
            if case DocumentSession.PDFError.unreadablePage = error {
                failedText = "読めないページがありました。そのページを撮り直してください。"
            } else {
                AppLog.error("PDF を作る", error)
                failedText = "空き容量を確かめてください。"
            }
            failed = true
        }
    }

    private func removeSharedPDF() {
        guard let url = sharedPDF else { return }
        sharedPDF = nil
        try? FileManager.default.removeItem(at: url)
    }

    private func close() {
        // 仕上げている途中のページがあれば、PDF にしたあとでも確かめる（そのページは PDF に入っていない）
        if doc.processing == 0, doc.exported || doc.pages.isEmpty {
            finish()
        } else {
            confirmDiscard = true
        }
    }

    private func finish() {
        doc.clear()
        dismiss()
    }
}

private struct EditTarget: Identifiable {
    let id: UUID
}

private struct ShareTarget: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    /// 共有・保存を最後まで終えた（やめたときは呼ばない）
    let completed: @MainActor () -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        let completed = completed
        vc.completionWithItemsHandler = { _, done, _, _ in
            if done { Task { @MainActor in completed() } }
        }
        return vc
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

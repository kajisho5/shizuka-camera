import AVFoundation
import CoreLocation
import Photos
import UIKit
import UniformTypeIdentifiers

/// 写真アプリへの保存と、ビューア用の一覧・削除（docs/01 §5 の Library、F11）。
/// 写真・動画のアプリ内の複製は持たず、写真ライブラリを正とする。
final class PhotoLibrary: @unchecked Sendable {
    static let albumTitle = "Sotto"
    private let defaults = UserDefaults.standard
    private let albumKey = "library.albumID"
    /// 追加のみの許可のあいだに保存した写真（読み書きの許可が出たらアルバムへ入れる）
    private let pendingKey = "library.pendingAssetIDs"
    private let lock = NSLock()
    /// アルバムを作っている途中の処理（lock の中で触る）
    private var albumCreation: Task<PHAssetCollection, Error>?

    /// ロック中の拡張（F10）で使うときの置き場。nil ならアプリ本体。
    /// ロック中は写真アプリに入れられたものだけを今回の分として覚え、入れられなかったものはここに書いて、
    /// 次にアプリを開いたときにアプリが写真アプリへ移す（LockedImport）。
    var lockedStore: LockedStore?
    /// ロック中に写真アプリへ入れたものの識別子（ビューアは今回撮った分だけを見せる。design-spec の F10）
    private var sessionIDs: [String] = []

    /// 保存できなかったとき。errorDescription はそのまま画面に出せる短い日本語（システムの文は AppLog に残す）
    enum SaveError: LocalizedError {
        /// 写真アプリに保存する許可がない
        case notAllowed
        /// 写真を写真アプリに入れられず、ファイルアプリに残した（notAllowed は許可がなかったとき。残した場所が違う）
        case photoKept(notAllowed: Bool)
        /// ビデオを写真アプリに入れられず、ファイルアプリに残した（notAllowed は許可がなかったとき。残した場所が違う）
        case videoKept(notAllowed: Bool)
        /// ビデオを写真アプリにも、ファイルアプリにも入れられなかった
        case videoLost(notAllowed: Bool)
        /// そのほか（画面に出す文）
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                return "写真に保存できません。設定アプリ→Sotto→写真で許可してください。"
            case .photoKept(notAllowed: true):
                return "写真に保存できません。撮った写真はファイルアプリの「Sotto」に残しました。設定アプリ→Sotto→写真で許可してください。"
            case .photoKept(notAllowed: false):
                return "写真アプリに入れられませんでした。写真はファイルアプリの「Sotto」→「\(PhotoLibrary.photoRescueFolder)」にあります。"
            case .videoKept(notAllowed: true):
                return "写真に保存できません。ビデオはファイルアプリの「Sotto」に残しました。設定アプリ→Sotto→写真で許可してください。"
            case .videoKept(notAllowed: false):
                return "写真アプリに入れられませんでした。ビデオはファイルアプリの「Sotto」→「\(PhotoLibrary.rescueFolder)」にあります。"
            case .videoLost(notAllowed: true):
                return "写真アプリに保存する許可がなく、ビデオをファイルアプリにも残せませんでした。設定アプリ→Sotto→写真で許可してください。"
            case .videoLost(notAllowed: false):
                return "写真アプリに入れられず、ビデオをファイルアプリにも残せませんでした。空き容量を確かめてください。"
            case .failed(let s):
                return s
            }
        }

        /// 許可がないことが原因か
        var isNotAllowed: Bool {
            switch self {
            case .notAllowed, .photoKept(notAllowed: true), .videoKept(notAllowed: true), .videoLost(notAllowed: true): return true
            default: return false
            }
        }
    }

    /// 写真アプリに入れられなかったビデオを残す、ファイルアプリの「Sotto」の中のフォルダ（許可がないときは「Sotto」の直下）
    static let rescueFolder = "保存できなかったビデオ"
    /// 写真アプリに入れられなかった写真を残すフォルダ（許可がないときは、ビデオと同じく「Sotto」の直下）
    static let photoRescueFolder = "保存できなかった写真"
    /// 写真を写真アプリに保存できなかったときの知らせ
    static let photoFailedText = "写真に保存できませんでした。空き容量を確かめてください。"

    // MARK: - 許可

    var readWriteStatus: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }

    private var canReadWrite: Bool {
        let s = readWriteStatus
        return s == .authorized || s == .limited
    }

    /// アルバムを作れる・探せるか。「一部の写真」（limited）のあいだはアルバムを作ることも探すこともできない（PhotoKit の決まり）
    /// https://developer.apple.com/documentation/photokit/delivering-an-enhanced-privacy-experience-in-your-photos-app
    private var canUseAlbum: Bool { readWriteStatus == .authorized }

    /// 写真アプリへの保存を断られている（読み書きも追加も許可が無く、まだ聞ける状態でもない）。撮る前に知らせるのに使う（A5）
    var saveDenied: Bool {
        if canReadWrite { return false }
        let s = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        return s == .denied || s == .restricted
    }

    /// 保存の前に、追加の許可を（まだなら）求める。読み書きが許可済みならそれで足りる。
    func ensureAddPermission() async -> Bool {
        if canReadWrite { return true }
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited: return true
        case .notDetermined:
            let s = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return s == .authorized || s == .limited
        default: return false
        }
    }

    /// ビューアを初めて開くときに読み書きの許可を求める（design-spec §2）
    func requestReadWrite() async -> PHAuthorizationStatus {
        if readWriteStatus == .notDetermined {
            let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            if s == .authorized || s == .limited { await flushPending() }
            return s
        }
        await flushPending()
        return readWriteStatus
    }

    /// 保存できる見込みがあるか。ロック中は置き場に書けるので常に保存できる。
    func canStore() async -> Bool {
        if lockedStore != nil { return true }
        return await ensureAddPermission()
    }

    // MARK: - 保存

    /// 撮った画像のデータをそのまま（撮影情報つきで）保存し、アルバム「Sotto」に入れる。
    /// 後から仕上げる方式（24MP）の仮の画像は photoProxy として渡し、写真アプリに仕上げてもらう。
    /// location は撮影場所（設定でオンにして許可があるときだけ。ロック中は付けない）。
    /// 失敗したとき、rescue が true ならファイルアプリに書いて残す（撮ったものを消さない）。false なら何も残さない
    /// （ロック中に撮った分の取り込みで、元のファイルが置き場にあるとき）。
    /// stored は写真アプリに入ったところで呼ぶ（アルバムに入れるのを待たない。置き場のファイルをすぐに消して、二重に入れないため）
    func savePhoto(_ photo: CapturedPhoto, location: CLLocation? = nil, rescue: Bool = true, stored: (() -> Void)? = nil) async throws {
        if let store = lockedStore {
            try await saveLocked(photo, store: store)
            return
        }
        let id: String?
        do {
            id = try await addPhoto(photo, location: location)
        } catch {
            guard rescue else { throw error }
            let notAllowed = (error as? SaveError)?.isNotAllowed ?? false
            do {
                try VideoFiles.write(photo: photo.data, folder: notAllowed ? nil : Self.photoRescueFolder)
            } catch let rescueError {
                AppLog.error("写真アプリに入れられなかった写真をファイルアプリに残す", rescueError)
                throw error
            }
            throw SaveError.photoKept(notAllowed: notAllowed)
        }
        stored?()
        if let id { await putInAlbum(id) }
    }

    private func addPhoto(_ photo: CapturedPhoto, location: CLLocation?) async throws -> String? {
        guard await ensureAddPermission() else { throw SaveError.notAllowed }
        let box = IDBox()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: photo.isProxy ? .photoProxy : .photo, data: photo.data, options: nil)
                if let location { req.location = location }
                box.value = req.placeholderForCreatedAsset?.localIdentifier
            }
        } catch {
            AppLog.error("写真を写真アプリに保存する", error)
            throw SaveError.failed(Self.photoFailedText)
        }
        return box.value
    }

    /// 録ったビデオのファイルを写真アプリに移し、アルバム「Sotto」に入れる。
    /// 保存できたらファイルは写真アプリに移る（残らない）。
    /// 失敗したとき、rescue が true ならファイルアプリの「保存できなかったビデオ」へ移して残す（録ったものを消さない）。
    /// false なら渡したファイルをそのまま残す（ロック中に撮った分の取り込みで、次に開いたときにやり直すため）。
    /// filename は写真アプリに残す元のファイル名（F35。nil は自動）。入れたビデオの識別子を返す（ロック中は nil）
    @discardableResult
    func saveVideo(_ url: URL, location: CLLocation? = nil, filename: String? = nil, rescue: Bool = true) async throws -> String? {
        if let store = lockedStore {
            try await saveLocked(video: url, store: store)
            return nil
        }
        do {
            return try await addVideo(url, location: location, filename: filename)
        } catch {
            guard rescue, FileManager.default.fileExists(atPath: url.path) else { throw error }
            let notAllowed = (error as? SaveError)?.isNotAllowed ?? false
            do {
                let name = filename ?? VideoFiles.defaultName(for: url)
                // 許可がないときは「Sotto」の直下（保存先「ファイルアプリ」と同じ所）、ほかは「保存できなかったビデオ」へ
                _ = try VideoFiles.moveTo(url, folder: notAllowed ? nil : Self.rescueFolder, name: name)
            } catch {
                AppLog.error("写真アプリに入れられなかったビデオをファイルアプリへ移す", error)
                throw SaveError.videoLost(notAllowed: notAllowed)
            }
            throw SaveError.videoKept(notAllowed: notAllowed)
        }
    }

    private func addVideo(_ url: URL, location: CLLocation?, filename: String?) async throws -> String? {
        guard await ensureAddPermission() else { throw SaveError.notAllowed }
        let box = IDBox()
        let name = filename ?? VideoFiles.defaultName(for: url)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.shouldMoveFile = true
                opts.originalFilename = name
                req.addResource(with: .video, fileURL: url, options: opts)
                if let location { req.location = location }
                box.value = req.placeholderForCreatedAsset?.localIdentifier
            }
        } catch {
            AppLog.error("ビデオを写真アプリに保存する", error)
            throw SaveError.failed("写真アプリに入れられませんでした。空き容量を確かめてください。")
        }
        guard let id = box.value else { return nil }
        await putInAlbum(id)
        return id
    }

    /// 写真アプリのビデオに「お気に入り」の印を付ける・外す（F35 の良いテイク）
    func setFavorite(_ id: String, _ on: Bool) async throws {
        guard canReadWrite else {
            throw SaveError.failed("良いテイクの印（お気に入り）を付けるには、写真アプリへのアクセスを「フルアクセス」にしてください。")
        }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw SaveError.failed("写真アプリにそのビデオが見つかりません。")
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).isFavorite = on
            }
        } catch {
            AppLog.error("お気に入りの印を変える", error)
            throw SaveError.failed("お気に入りの印を変えられませんでした。もう一度試してください。")
        }
    }

    // MARK: - ロック中（F10）

    /// 先にデータを置き場に書いてから写真アプリに入れ、入ったら置き場のファイルを消して識別子だけを残す（アルバムへはアプリが入れる）。
    /// ロック中の画面はいつ終わらされてもおかしくないので、入れている途中で終わらされても、置き場の写真を次にアプリが取り込める。
    /// 写真アプリに入れられなければ（許可がない・失敗）、置き場に残す。
    private func saveLocked(_ photo: CapturedPhoto, store: LockedStore) async throws {
        let file: URL?
        do {
            file = try store.write(photo: photo.data, proxy: photo.isProxy)
        } catch {
            // 空きが無いなど。写真アプリには入れられるかもしれないので続ける
            AppLog.error("ロック中の写真を置き場に書く", error)
            file = nil
        }
        if PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized || canReadWrite {
            let box = IDBox()
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: photo.isProxy ? .photoProxy : .photo, data: photo.data, options: nil)
                    box.value = req.placeholderForCreatedAsset?.localIdentifier
                }
                if let file { try? FileManager.default.removeItem(at: file) }
                if let id = box.value { rememberLocked(id, store: store) }
                return
            } catch {
                // 置き場に書いた分が残る（下）
                AppLog.error("ロック中の写真を写真アプリに保存する", error)
            }
        }
        guard file != nil else { throw SaveError.failed("写真を保存できませんでした。空き容量を確かめてください。") }
    }

    private func saveLocked(video url: URL, store: LockedStore) async throws {
        if PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized || canReadWrite {
            let box = IDBox()
            let name = VideoFiles.defaultName(for: url)
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    let opts = PHAssetResourceCreationOptions()
                    opts.shouldMoveFile = true
                    opts.originalFilename = name
                    req.addResource(with: .video, fileURL: url, options: opts)
                    box.value = req.placeholderForCreatedAsset?.localIdentifier
                }
                if let id = box.value { rememberLocked(id, store: store) }
                try? FileManager.default.removeItem(at: url)
                return
            } catch {
                // 置き場に移す（下）
            }
        }
        // はじめから置き場に書いた録画（L6）は、そのまま残す
        if store.contains(url) { return }
        do {
            try store.move(video: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            AppLog.error("ロック中のビデオを置き場に移す", error)
            throw SaveError.failed("ビデオを保存できませんでした。空き容量を確かめてください。")
        }
    }

    private func rememberLocked(_ id: String, store: LockedStore) {
        lock.withLock { sessionIDs.append(id) }
        // アルバムに入れるのは次にアプリを開いたとき。書けなくても写真アプリには入っている
        try? store.append(assetID: id)
    }

    /// アプリを開いたとき、ロック中に写真アプリへ入れたものをアルバムに入れる（LockedImport から）
    func adoptLocked(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        for id in ids { addPending(id) }
        await flushPending()
    }

    private func putInAlbum(_ id: String) async {
        if canUseAlbum {
            do {
                try await addToAlbum([id])
            } catch {
                // アルバムに入れられなかった分は覚えておき、次の機会に入れ直す
                addPending(id)
            }
        } else {
            addPending(id)
        }
    }

    private func addPending(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        var ids = defaults.stringArray(forKey: pendingKey) ?? []
        // ロック中に撮った分は、アプリを開くたびに同じ ID で来ることがあるので重ねない
        guard !ids.contains(id) else { return }
        ids.append(id)
        defaults.set(ids, forKey: pendingKey)
    }

    /// 追加のみ・一部の写真のあいだに保存した写真をアルバムに入れる（すべての写真を許可されたとき）
    func flushPending() async {
        let ids = lock.withLock { defaults.stringArray(forKey: pendingKey) ?? [] }
        guard !ids.isEmpty, canUseAlbum else { return }
        do {
            try await addToAlbum(ids)
            lock.withLock {
                let now = defaults.stringArray(forKey: pendingKey) ?? []
                defaults.set(now.filter { !ids.contains($0) }, forKey: pendingKey)
            }
        } catch {
            // 次の機会に入れ直す
        }
    }

    private func addToAlbum(_ ids: [String]) async throws {
        let album = try await albumCollection()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
        }
    }

    /// アルバム「Sotto」。名前を変えられても見つけられるよう、作ったときの識別子を覚える。
    /// 保存が重なっても 1 つだけ作るように、作っている途中なら、その結果を待つ
    func albumCollection() async throws -> PHAssetCollection {
        if let found = existingAlbum() { return found }
        let task: Task<PHAssetCollection, Error> = lock.withLock {
            if let running = albumCreation { return running }
            let t = Task {
                // 前の作成が終わった直後に来たときは、作ったアルバムを使う
                if let found = self.existingAlbum() { return found }
                return try await self.createAlbum()
            }
            albumCreation = t
            return t
        }
        defer { lock.withLock { if albumCreation == task { albumCreation = nil } } }
        return try await task.value
    }

    private func createAlbum() async throws -> PHAssetCollection {
        let box = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.albumTitle)
            box.value = req.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = box.value,
              let c = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw SaveError.failed("アルバム「\(Self.albumTitle)」を作れませんでした")
        }
        defaults.set(id, forKey: albumKey)
        return c
    }

    func existingAlbum() -> PHAssetCollection? {
        guard canUseAlbum else { return nil }
        if let id = defaults.string(forKey: albumKey),
           let c = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject {
            return c
        }
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", Self.albumTitle)
        if let c = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts).firstObject {
            defaults.set(c.localIdentifier, forKey: albumKey)
            return c
        }
        return nil
    }

    // MARK: - 一覧・削除

    /// アルバムの写真とビデオ（新しい順）。読み書きの許可が無ければ空。
    /// 「一部の写真」のあいだはアルバムを探せないので、選ばれている写真とビデオを出す（design-spec の S-06。
    /// このアプリが保存したものはシステムが選ばれた分に入れる）
    func albumAssets() -> [PHAsset] {
        guard let result = fetchAlbum(limit: 0) else { return [] }
        var list: [PHAsset] = []
        list.reserveCapacity(result.count)
        result.enumerateObjects { a, _, _ in list.append(a) }
        return list
    }

    /// アルバムのいちばん新しい 1 つ（左下のサムネイル）。全部を並べないので、枚数が多くても待たせない。
    /// known は、許可とアルバムがあって探せたか（探せて何も無ければ、アルバムは空）
    func latestAsset() -> (known: Bool, asset: PHAsset?) {
        let found = fetchAlbum(limit: 1)
        return (found != nil, found?.firstObject)
    }

    /// limit は探す数の上限（0 は全部）。許可やアルバムが無ければ nil
    private func fetchAlbum(limit: Int) -> PHFetchResult<PHAsset>? {
        let opts = PHFetchOptions()
        opts.fetchLimit = limit
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType = %d OR mediaType = %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        if lockedStore != nil {
            // ロック中は今回撮った分だけ（design-spec の F10）
            let ids = lock.withLock { sessionIDs }
            guard !ids.isEmpty, canReadWrite else { return nil }
            return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: opts)
        }
        if readWriteStatus == .limited { return PHAsset.fetchAssets(with: opts) }
        return existingAlbum().map { PHAsset.fetchAssets(in: $0, options: opts) }
    }

    /// 写真ライブラリから消す（システムの確認ダイアログが出る）。消したら true。
    func delete(_ asset: PHAsset) async -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([asset] as NSArray)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - 画像

    func thumbnail(for asset: PHAsset, size: CGSize) async -> UIImage? {
        await requestImage(asset, size: size, mode: .aspectFill)
    }

    func displayImage(for asset: PHAsset, size: CGSize) async -> UIImage? {
        await requestImage(asset, size: size, mode: .aspectFit)
    }

    /// 元の写真が iCloud にあって displayImage で読めないときに、iPhone に残っている小さな画像を読む
    func roughImage(for asset: PHAsset, size: CGSize) async -> UIImage? {
        await requestImage(asset, size: size, mode: .aspectFit, delivery: .fastFormat)
    }

    /// highQualityFormat・fastFormat は結果を 1 回だけ返す。画面から外れた（タスクが取り消された）ら、読むのもやめる
    private func requestImage(_ asset: PHAsset, size: CGSize, mode: PHImageContentMode,
                              delivery: PHImageRequestOptionsDeliveryMode = .highQualityFormat) async -> UIImage? {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = delivery
        opts.isNetworkAccessAllowed = false
        opts.resizeMode = .fast
        let request = ImageRequest()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                guard request.wait(cont) else { return }
                request.started(PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: mode, options: opts) { image, _ in
                    request.finish(image)
                })
            }
        } onCancel: {
            request.cancel()
        }
    }

    /// 画像の頼み 1 つ。届いたとき・取り消したときの、早いほうで 1 回だけ返す
    private final class ImageRequest: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<UIImage?, Never>?
        private var id: PHImageRequestID?
        private var cancelled = false

        /// 返す先を預かる。もう取り消されていれば、頼まずに返して false
        func wait(_ c: CheckedContinuation<UIImage?, Never>) -> Bool {
            let go = lock.withLock {
                if !cancelled { cont = c }
                return !cancelled
            }
            if !go { c.resume(returning: nil) }
            return go
        }

        func started(_ id: PHImageRequestID) {
            let late = lock.withLock {
                self.id = id
                return cancelled
            }
            if late { PHImageManager.default().cancelImageRequest(id) }
        }

        func finish(_ image: UIImage?) {
            let c = lock.withLock {
                defer { cont = nil }
                return cont
            }
            c?.resume(returning: image)
        }

        func cancel() {
            let id = lock.withLock {
                cancelled = true
                return self.id
            }
            if let id { PHImageManager.default().cancelImageRequest(id) }
            finish(nil)
        }
    }

    /// ビデオを再生するための項目（端末にあるものだけ。iCloud からは読まない）
    func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = false
        opts.version = .current
        opts.deliveryMode = .highQualityFormat
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: opts) { item, _ in
                cont.resume(returning: item)
            }
        }
    }

    /// 共有用にビデオの元のファイルを一時フォルダに書き出す
    func exportVideo(_ asset: PHAsset) async -> URL? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let res = resources.first(where: { $0.type == .fullSizeVideo }) ?? resources.first(where: { $0.type == .video }),
              let folder = try? VideoFiles.shareFolder() else { return nil }
        let url = folder.appendingPathComponent(res.filename ?? "video.mov")
        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = false
        do {
            try await PHAssetResourceManager.default().writeData(for: res, toFile: url, options: opts)
            return url
        } catch {
            AppLog.error("共有するビデオを書き出す", error)
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    /// 共有用に写真の元のデータを一時フォルダに書き出す。
    /// 拡張子は読めたデータの形式に合わせる（編集した写真は元のファイルが HEIF でも JPEG で届くことがある）
    func exportPhoto(_ asset: PHAsset) async -> URL? {
        guard let original = await originalData(for: asset) else { return nil }
        let file = PHAssetResource.assetResources(for: asset).first?.filename ?? "photo.heic"
        do {
            var url = try VideoFiles.shareFolder().appendingPathComponent(file)
            if let ext = original.uti.flatMap({ UTType($0)?.preferredFilenameExtension }) {
                url = url.deletingPathExtension().appendingPathExtension(ext)
            }
            try original.data.write(to: url, options: .atomic)
            return url
        } catch {
            AppLog.error("共有する写真を書き出す", error)
            return nil
        }
    }

    /// 元のデータと、その形式（UTI）を読む。編集した写真では元のファイルと形式が変わることがある
    private func originalData(for asset: PHAsset) async -> (data: Data, uti: String?)? {
        let opts = PHImageRequestOptions()
        opts.isNetworkAccessAllowed = false
        opts.version = .current
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, uti, _, _ in
                cont.resume(returning: data.map { ($0, uti) })
            }
        }
    }
}

/// performChanges の中で作った識別子を外に出すための入れ物
private final class IDBox: @unchecked Sendable {
    var value: String?
}

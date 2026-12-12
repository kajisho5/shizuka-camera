import Foundation
import LockedCameraCapture

/// ロック中の拡張（F10）が置き場に残したものを、アプリを開いたときに写真アプリへ移す。
/// 移し終えた置き場は消す。移せなかった（許可がない・失敗）ものは残し、次に開いたときにやり直す。
/// https://developer.apple.com/documentation/lockedcameracapture/lockedcameracapturemanager
enum LockedImport {
    /// 移している最中か。アプリが前に出るたびに呼ばれるので、写真の許可の確認などで
    /// 一度後ろに回って戻ったときに 2 本目が同じファイルを移し、二重に保存しないようにする
    @MainActor private static var running = false
    /// 移している最中に新しい置き場が届いたら、終わったあとにもう 1 回回す
    @MainActor private static var again = false

    /// 移した写真・ビデオの数
    @MainActor
    static func run(_ library: PhotoLibrary) async -> Int {
        guard !running else { again = true; return 0 }
        running = true
        defer { running = false }
        var moved = 0
        repeat {
            again = false
            moved += await runOnce(library)
        } while again
        return moved
    }

    /// 拡張からアプリへ移ったとき、いま撮った置き場はアプリが動き出した少しあとに届く（Apple の資料）。
    /// 届いた知らせを受けて移す。アプリが動いているあいだずっと待つ
    /// https://developer.apple.com/documentation/lockedcameracapture/lockedcameracapturemanager/sessioncontentupdates
    @MainActor
    static func watch(_ onUpdate: @MainActor @escaping () -> Void) async {
        for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
            switch update {
            case .initial, .added: onUpdate()
            case .removed: break
            @unknown default: break
            }
        }
    }

    @MainActor
    private static func runOnce(_ library: PhotoLibrary) async -> Int {
        let manager = LockedCameraCaptureManager.shared
        var moved = 0
        for dir in manager.sessionContentURLs {
            let store = LockedStore(directory: dir)
            // 写真アプリには入っているもの：アルバムに入れる
            await library.adoptLocked(store.assetIDs())
            var failed = false
            for file in store.files() {
                do {
                    switch file.pathExtension {
                    case LockedStore.videoExtension:
                        // 写しは作らない（4K・ProRes は何 GB にもなる）。成功すれば写真アプリへ移り、失敗すれば置き場に残る
                        try await library.saveVideo(file, rescue: false)
                    default:
                        let data = try Data(contentsOf: file)
                        try await library.savePhoto(CapturedPhoto(data: data, isProxy: file.pathExtension == LockedStore.proxyExtension))
                        try? FileManager.default.removeItem(at: file)
                    }
                    moved += 1
                } catch {
                    failed = true
                }
            }
            if !failed {
                try? await manager.invalidateSessionContent(at: dir)
            }
        }
        return moved
    }
}

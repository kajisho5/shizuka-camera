import Foundation
import LockedCameraCapture

/// ロック中の拡張（F10）が置き場に残したものを、アプリを開いたときに写真アプリへ移す。
/// 移し終えた置き場は消す。移せなかった（許可がない・失敗）ものは残し、次に開いたときにやり直す。
/// https://developer.apple.com/documentation/lockedcameracapture/lockedcameracapturemanager
enum LockedImport {
    /// 移している最中か。アプリが前に出るたびに呼ばれるので、写真の許可の確認などで
    /// 一度後ろに回って戻ったときに 2 本目が同じファイルを移し、二重に保存しないようにする
    @MainActor private static var running = false

    /// 移した写真・ビデオの数
    @MainActor
    static func run(_ library: PhotoLibrary) async -> Int {
        guard !running else { return 0 }
        running = true
        defer { running = false }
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
                        // saveVideo は失敗しても渡したファイルを消すので、写しを渡して元は成功まで残す
                        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
                        try FileManager.default.copyItem(at: file, to: copy)
                        try await library.saveVideo(copy)
                        try? FileManager.default.removeItem(at: file)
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

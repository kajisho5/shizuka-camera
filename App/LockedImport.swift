import AVFoundation
import Foundation
import LockedCameraCapture

/// ロック中の拡張（F10）が置き場に残したものを、アプリを開いたときに写真アプリへ移す。
/// 移し終えた置き場は消す。移せなかった（許可がない・失敗）ものは残し、次に開いたときにやり直す。
/// 読めないビデオは「保存できなかったビデオ」へ移す（L7）。
/// https://developer.apple.com/documentation/lockedcameracapture/lockedcameracapturemanager
enum LockedImport {
    /// 移している最中か。アプリが前に出るたびに呼ばれるので、写真の許可の確認などで
    /// 一度後ろに回って戻ったときに 2 本目が同じファイルを移し、二重に保存しないようにする
    @MainActor private static var running = false
    /// 移している最中に新しい置き場が届いたら、終わったあとにもう 1 回回す
    @MainActor private static var again = false

    /// 取り込みの結果
    struct Outcome {
        /// 移した写真・ビデオの数
        var moved = 0
        /// 読めなかった（拡張が書き終える前に終わらされた）ので「保存できなかったビデオ」へ移したビデオの数（L7）
        var unreadable = 0
        /// 写真アプリへの保存を断られている（L7）
        var denied = false
        /// 許可のほかの理由で入れられなかったものがある（置き場に残し、次に開いたときにやり直す）
        var failed = false
    }

    @MainActor
    static func run(_ library: PhotoLibrary) async -> Outcome {
        guard !running else { again = true; return Outcome() }
        running = true
        defer { running = false }
        var total = Outcome()
        repeat {
            again = false
            let o = await runOnce(library)
            total.moved += o.moved
            total.unreadable += o.unreadable
            total.denied = total.denied || o.denied
            total.failed = total.failed || o.failed
        } while again
        return total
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
    private static func runOnce(_ library: PhotoLibrary) async -> Outcome {
        let manager = LockedCameraCaptureManager.shared
        var out = Outcome()
        let places = manager.sessionContentURLs
        guard !places.isEmpty else { return out }
        // 移している途中でアプリが裏へ回っても、少しのあいだ続けられるようにする
        let endWork = HostActions.app.beginBackgroundWork("ロック中に撮った分の取り込み")
        defer { endWork() }
        for dir in places {
            let store = LockedStore(directory: dir)
            let files: [URL]
            do {
                // 写真アプリには入っているもの：アルバムに入れる
                try await library.adoptLocked(store.assetIDs())
                files = try store.files()
            } catch {
                // 置き場を読めない：撮った分が入っているかもしれないので、消さずに残して次に開いたときにやり直す
                AppLog.error("ロック中に撮った分の置き場を読む", error)
                out.failed = true
                continue
            }
            var failed = false
            for file in files {
                do {
                    switch file.pathExtension {
                    case LockedStore.videoExtension:
                        // 拡張が書き終える前に終わらされたビデオは読めない。何度やり直しても入らないので、
                        // ファイルアプリの「保存できなかったビデオ」へ移す（L7）
                        if !(await playable(file)) {
                            _ = try VideoFiles.moveTo(file, folder: PhotoLibrary.rescueFolder, name: VideoFiles.defaultName(for: file))
                            out.unreadable += 1
                            continue
                        }
                        // 写しは作らない（4K・ProRes は何 GB にもなる）。成功すれば写真アプリへ移り、失敗すれば置き場に残る
                        try await library.saveVideo(file, rescue: false)
                    default:
                        // 大きな写真（ProRAW は 1 枚で数十 MB）を読むあいだ、画面を止めない
                        let data = try await Task.detached(priority: .utility) { try Data(contentsOf: file) }.value
                        // 写真アプリに入ったらすぐに消す（アルバムに入れるのを待つあいだに終わらされても、次に二重に入れない）
                        try await library.savePhoto(CapturedPhoto(data: data, isProxy: file.pathExtension == LockedStore.proxyExtension),
                                                    rescue: false, stored: { try? FileManager.default.removeItem(at: file) })
                    }
                    out.moved += 1
                } catch PhotoLibrary.SaveError.notAllowed {
                    // 許可が無いあいだは、ほかのファイルも入らない。置き場に残して、知らせる（L7）
                    failed = true
                    out.denied = true
                    break
                } catch {
                    AppLog.error("ロック中に撮った分を写真アプリに入れる", error)
                    failed = true
                    out.failed = true
                }
            }
            if !failed {
                try? await manager.invalidateSessionContent(at: dir)
            }
            if out.denied { break }
        }
        return out
    }

    /// ビデオとして読めるか（長さがあり、再生できる）
    private static func playable(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let ok = try? await asset.load(.isPlayable), ok,
              let d = try? await asset.load(.duration) else { return false }
        return d.seconds.isFinite && d.seconds > 0
    }
}

import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// ファイルアプリに見える場所（アプリの書類のフォルダ）にビデオを置く（F35 の保存先「ファイルアプリ」）。
/// 写真アプリに入れられなかった写真も、消さずにここへ書く。
/// Info.plist の UIFileSharingEnabled と LSSupportsOpeningDocumentsInPlace で、ファイルアプリの「このiPhone内」に出る
enum VideoFiles {
    enum FileError: LocalizedError {
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .failed(let s): return s
            }
        }
    }

    static func folder(_ sub: String? = nil) throws -> URL {
        do {
            var url = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            if let sub { url.appendPathComponent(sub, isDirectory: true) }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            AppLog.error("ファイルアプリの保存先を作る", error)
            throw FileError.failed("ファイルアプリの保存先を作れませんでした。空き容量を確かめてください。")
        }
    }

    /// 空いている名前を選んで、そこへ置き終わるまでを 1 つずつ行うための鍵。
    /// 名前は秒までなので、同時撮影の 2〜4 枚や連写をいっせいに残すと同じ名前を選び、上書きし合って 1 枚しか残らない
    private static let placing = NSLock()

    /// 同じ名前があれば「_2」「_3」を付けた名前
    static func freeURL(in dir: URL, name: String) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = dir.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base)_\(n)" + (ext.isEmpty ? "" : ".\(ext)"))
            n += 1
        }
        return url
    }

    /// 写真アプリに入れられなかった写真を、書類のフォルダ（sub があればその中）に書く。名前は撮った日時（Sotto-20260101-120000.heic のように）
    static func write(photo data: Data, folder sub: String?) throws {
        // 中身の形式（HEIF・JPEG・DNG）に合わせた拡張子を付ける
        let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
        let file = name(at: Date(), ext: type?.preferredFilenameExtension ?? "heic")
        let dir = try folder(sub)
        try placing.withLock { try data.write(to: freeURL(in: dir, name: file), options: .atomic) }
    }

    /// 録ったファイルに付ける名前（録り始めた時刻）。写真アプリの情報・共有・ファイルアプリで見える
    static func defaultName(for url: URL) -> String {
        let made = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
        return name(at: made, ext: url.pathExtension.isEmpty ? "mov" : url.pathExtension)
    }

    /// 「Sotto-20270105-093000.heic」
    private static func name(at date: Date, ext: String) -> String {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyyMMdd-HHmmss"
        return "Sotto-\(time.string(from: date)).\(ext)"
    }

    /// 共有のために書き出すファイルの置き場（一時フォルダの中）。前の分が残っていれば消してから作る
    static func shareFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 録ったファイルを書類のフォルダへ移す
    static func move(_ url: URL, name: String) throws -> URL {
        try moveTo(url, folder: nil, name: name)
    }

    /// 録ったファイルを書類のフォルダ（sub があればその中）へ移す
    static func moveTo(_ url: URL, folder sub: String?, name: String) throws -> URL {
        let dir = try folder(sub)
        do {
            return try placing.withLock {
                let dest = freeURL(in: dir, name: name)
                try FileManager.default.moveItem(at: url, to: dest)
                return dest
            }
        } catch {
            AppLog.error("ビデオをファイルアプリへ移す", error)
            throw FileError.failed("ファイルアプリにビデオを保存できませんでした。空き容量を確かめてください。")
        }
    }
}

/// プロキシ（F35）：1080p の HEVC の軽いビデオを、書類のフォルダの「Proxy」に作る
enum ProxyMaker {
    static func make(from url: URL, name: String) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHEVC1920x1080) else {
            throw VideoFiles.FileError.failed("このビデオからはプロキシを作れませんでした")
        }
        let stem = (name as NSString).deletingPathExtension
        let dest = VideoFiles.freeURL(in: try VideoFiles.folder("Proxy"), name: stem + "_proxy.mov")
        do {
            try await session.export(to: dest, as: .mov)
        } catch {
            AppLog.error("プロキシを作る", error)
            throw VideoFiles.FileError.failed("プロキシを作れませんでした。")
        }
        return dest
    }
}

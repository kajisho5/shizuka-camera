import AVFoundation

/// ファイルアプリに見える場所（アプリの書類のフォルダ）にビデオを置く（F35 の保存先「ファイルアプリ」）。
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

    /// 録ったファイルを書類のフォルダへ移す
    static func move(_ url: URL, name: String) throws -> URL {
        try moveTo(url, folder: nil, name: name)
    }

    /// 録ったファイルを書類のフォルダ（sub があればその中）へ移す
    static func moveTo(_ url: URL, folder sub: String?, name: String) throws -> URL {
        let dest = freeURL(in: try folder(sub), name: name)
        do {
            try FileManager.default.moveItem(at: url, to: dest)
        } catch {
            AppLog.error("ビデオをファイルアプリへ移す", error)
            throw FileError.failed("ファイルアプリにビデオを保存できませんでした。空き容量を確かめてください。")
        }
        return dest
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

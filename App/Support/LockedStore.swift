import Foundation

/// ロック中の拡張（F10）が、写真アプリに入れられなかった写真・ビデオと、入れられたものの識別子を書く置き場。
/// 場所は LockedCameraCaptureSession.sessionContentURL（拡張の入れ物の中）。
/// アプリは次に開いたとき LockedCameraCaptureManager から同じ場所を受け取り、写真アプリに移してから消す。
struct LockedStore: Sendable {
    let directory: URL

    static let photoExtension = "photo"
    static let proxyExtension = "proxy"
    static let videoExtension = "mov"
    static let idsFile = "assets.txt"

    /// 写真を書いて、書いた場所を返す
    func write(photo data: Data, proxy: Bool) throws -> URL {
        try ensureDirectory()
        let url = directory.appendingPathComponent(Self.newName(proxy ? Self.proxyExtension : Self.photoExtension))
        try data.write(to: url, options: .atomic)
        return url
    }

    func move(video url: URL) throws {
        try ensureDirectory()
        try FileManager.default.moveItem(at: url, to: directory.appendingPathComponent(Self.newName(Self.videoExtension)))
    }

    /// 録画をはじめから書く先（L6）。拡張が途中で終わらされても、書いた所までのファイルが置き場に残り、アプリが取り込める
    func newVideoURL() throws -> URL {
        try ensureDirectory()
        return directory.appendingPathComponent(Self.newName(Self.videoExtension))
    }

    /// url がこの置き場の中のファイルか
    func contains(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path
    }

    /// 写真アプリに入れたものの識別子を 1 行ずつ足す
    func append(assetID: String) throws {
        try ensureDirectory()
        let url = directory.appendingPathComponent(Self.idsFile)
        let line = Data((assetID + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: line)
        } else {
            try line.write(to: url, options: .atomic)
        }
    }

    /// 書いた識別子。読めないときは投げる（無いものとして置き場を消すと、アルバムに入れられなくなるため）
    func assetIDs() throws -> [String] {
        let url = directory.appendingPathComponent(Self.idsFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let s = try String(contentsOf: url, encoding: .utf8)
        return s.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    /// 撮った順（名前の先頭が時刻）のファイル。読めないときは投げる（空とみなして置き場を消すと、撮った分が無くなるため）
    func files() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let kinds: Set<String> = [Self.photoExtension, Self.proxyExtension, Self.videoExtension]
        return names.filter { kinds.contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private static func newName(_ ext: String) -> String {
        let ms = Int64(Date().timeIntervalSince1970 * 1000)
        return String(format: "%015lld-%@.%@", ms, UUID().uuidString, ext)
    }
}

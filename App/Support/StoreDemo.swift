import UIKit

/// App Store のスクリーンショットを撮るための場面（シミュレータだけ）。
/// シミュレータにはカメラが無いので、起動の引数で決めた状態の画面を、渡した画像をプレビューにして出す。
/// 実機のビルドでは scene は必ず nil で、何もしない（docs/05 §12）。
enum StoreDemo {
    /// 場面の番号（-storeScene 1〜5）。1 写真、2 録画中、3「写り」の帯、4 書類、5 QR
    static let scene: Int? = {
        #if targetEnvironment(simulator)
        return value(after: "-storeScene").flatMap(Int.init)
        #else
        return nil
        #endif
    }()

    static var active: Bool { scene != nil }

    /// プレビューの代わりに出す画像（-storeImage に Mac の上のファイルの場所を渡す）
    @MainActor static let image: UIImage? = {
        #if targetEnvironment(simulator)
        return value(after: "-storeImage").flatMap(UIImage.init(contentsOfFile:))
        #else
        return nil
        #endif
    }()

    private static func value(after name: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
}

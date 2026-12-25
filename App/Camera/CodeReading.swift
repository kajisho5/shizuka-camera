import AVFoundation
import SwiftUI

/// 読み取るコードの種類（F8 の QR、F53 の JAN などのバーコード）。写真のモードで AVCaptureMetadataOutput に渡す。
/// 種類は AVMetadataObject.ObjectType のうち、Apple の資料で iOS 7〜8 から使えて非推奨でないもの（資料の JSON で確かめた）：
/// https://developer.apple.com/documentation/avfoundation/avmetadataobject/objecttype
/// 読めるかどうかはカメラ・フォーマットによるので、つなぐときに availableMetadataObjectTypes に含まれるものだけを使う
enum CodeKind: CaseIterable, Sendable {
    case qr, dataMatrix, pdf417, aztec
    case ean13, ean8, upce, itf14
    case code128, code39, code93

    init?(_ type: AVMetadataObject.ObjectType) {
        guard let k = Self.allCases.first(where: { $0.objectType == type }) else { return nil }
        self = k
    }

    var objectType: AVMetadataObject.ObjectType {
        switch self {
        case .qr: return .qr
        case .dataMatrix: return .dataMatrix
        case .pdf417: return .pdf417
        case .aztec: return .aztec
        case .ean13: return .ean13
        case .ean8: return .ean8
        case .upce: return .upce
        case .itf14: return .itf14
        case .code128: return .code128
        case .code39: return .code39
        case .code93: return .code93
        }
    }

    /// 読み取りを頼む種類（この中から、カメラが読めるものだけを選んで使う）
    static var objectTypes: [AVMetadataObject.ObjectType] { allCases.map(\.objectType) }

    /// 2 次元のコード（中身が文や URL のことがある）。1 次元のバーコードは番号として出すだけで、開くボタンは出さない
    var isTwoDimensional: Bool {
        switch self {
        case .qr, .dataMatrix, .pdf417, .aztec: return true
        default: return false
        }
    }
}

/// 読み取ったコード（F8・F53）。中身は端末の中だけで扱い、ネットで調べない
struct ReadCode: Equatable, Sendable {
    let kind: CodeKind
    let text: String

    /// 開ける URL（http／https）。2 次元のコードのときだけ（1 次元のバーコードは番号なので開かない）
    var url: URL? {
        guard kind.isTwoDimensional, let u = URL(string: text), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return u
    }

    /// バナーの見出し
    var title: String {
        switch kind {
        case .qr: return url != nil ? "QR コード・Web サイト" : "QR コード・テキスト"
        case .dataMatrix: return url != nil ? "Data Matrix・Web サイト" : "Data Matrix・テキスト"
        case .pdf417: return url != nil ? "PDF417・Web サイト" : "PDF417・テキスト"
        case .aztec: return url != nil ? "Aztec・Web サイト" : "Aztec・テキスト"
        // EAN-13 のうち 978・979 で始まるものは本の番号（ISBN）
        case .ean13: return text.hasPrefix("978") || text.hasPrefix("979") ? "ISBN（本の番号）" : "JAN コード"
        case .ean8: return "JAN コード（短縮）"
        case .upce: return "UPC コード"
        case .itf14: return "ITF コード（箱の番号）"
        case .code128: return "バーコード（Code 128）"
        case .code39: return "バーコード（Code 39）"
        case .code93: return "バーコード（Code 93）"
        }
    }

    /// バナーに出す中身（URL は場所の名前、ほかはそのまま）
    var shown: String {
        url?.host() ?? text
    }
}

/// 読み取ったコードのバナー（S-01-qr。F53 でバーコードも）。見出し・中身と「コピー」、Web サイトのときだけ「開く」
struct CodeBanner: View {
    let code: ReadCode
    let copy: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: code.kind.isTwoDimensional ? "qrcode" : "barcode")
                .font(.system(size: 20))
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(code.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.dim)
                Text(code.shown)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            bannerButton("コピー", action: copy)
            if code.url != nil { bannerButton("開く", action: open) }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .camGlass(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(code.kind.isTwoDimensional ? "コード" : "バーコード")
    }

    private func bannerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(Capsule().fill(Theme.ink))
            .frame(minHeight: 44)
            .buttonStyle(.plain)
    }
}

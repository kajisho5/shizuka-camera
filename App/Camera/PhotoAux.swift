import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

/// HDR と奥行きを残す（F49）。写真を書き直す（縦横比の切り抜き・LUT・写り）ときに、元の写真に付いている
/// 補助データ（HDR のゲインマップ・奥行き・人物などのマット）を読み、本体と同じように切り抜いて書き戻す。
///
/// 使った Apple の部品（資料の JSON で確かめた。どれも iOS 11 以降、ISO のゲインマップは iOS 18 以降）：
/// - 読む：CGImageSourceCopyAuxiliaryDataInfoAtIndex
///   https://developer.apple.com/documentation/imageio/cgimagesourcecopyauxiliarydatainfoatindex(_:_:_:)
/// - 書く：CGImageDestinationAddAuxiliaryDataInfo（画像を足したあとに呼ぶと、その画像に付く）
///   https://developer.apple.com/documentation/imageio/cgimagedestinationaddauxiliarydatainfo(_:_:_:)
/// - 中身：kCGImageAuxiliaryDataInfoData（画素）、kCGImageAuxiliaryDataInfoDataDescription（Width・Height・BytesPerRow・PixelFormat）、
///   kCGImageAuxiliaryDataInfoMetadata（ゲインマップの強さなど。寸法は持たないのでそのまま残す）
///   https://developer.apple.com/documentation/imageio/kcgimageauxiliarydatainfodatadescription
/// - 1 画素の大きさ：CVPixelFormatDescriptionCreateWithPixelFormatType の kCVPixelFormatBitsPerBlock
///   https://developer.apple.com/documentation/corevideo/cvpixelformatdescriptioncreatewithpixelformattype(_:_:)
///
/// 補助データは本体と同じ画素の向き（向きの情報を当てる前）で入っている。本体も画素の向きを変えずに書き直すので、
/// 切り抜く範囲は本体の画素の座標で渡し、補助データの寸法に合わせて縮めて使う。
enum PhotoAux {
    enum Kind: Sendable {
        /// HDR のゲインマップ（明るい所をどれだけ明るく見せるかの比）。色を変えても比としては使える
        case gainMap
        /// 奥行き・視差。カメラの校正値（全体の画角が前提）を持つので、切り抜いたら残さない
        case depth
        /// 人物・肌・髪などのマット（形だけ）
        case matte
    }

    /// 読む補助データの種類（資料で確かめたもの）
    private static let types: [(CFString, Kind)] = [
        (kCGImageAuxiliaryDataTypeHDRGainMap, .gainMap),   // iOS 14.1
        (kCGImageAuxiliaryDataTypeISOGainMap, .gainMap),   // iOS 18
        (kCGImageAuxiliaryDataTypeDepth, .depth),
        (kCGImageAuxiliaryDataTypeDisparity, .depth),
        (kCGImageAuxiliaryDataTypePortraitEffectsMatte, .matte),            // iOS 12
        (kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte, .matte),   // iOS 13
        (kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte, .matte),   // iOS 13
        (kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte, .matte),  // iOS 13
        (kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte, .matte), // iOS 14.1
        (kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte, .matte),    // iOS 14.1
    ]

    struct Item {
        let type: CFString
        let kind: Kind
        var info: [CFString: Any]
    }

    /// 写真の 1 枚目に付いている補助データのうち、keep の種類だけを読む
    static func read(_ src: CGImageSource, keep: Set<Kind>) -> [Item] {
        guard !keep.isEmpty else { return [] }
        var out: [Item] = []
        for (type, kind) in types where keep.contains(kind) {
            guard let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, type) as? [CFString: Any] else { continue }
            out.append(Item(type: type, kind: kind, info: info))
        }
        return out
    }

    /// 本体の画素の座標で rect を切り抜いたのに合わせて、補助データを切り抜く。
    /// 奥行き・視差は残さない（校正値が切り抜く前の画角のままになるため）。
    /// 1 画素の大きさが決まらない形式（ブロック単位・複数の面）も残さない（正しく切れないものを書かない）
    static func cropped(_ items: [Item], mainWidth: Int, mainHeight: Int, rect: CGRect) -> [Item] {
        items.compactMap { item in
            item.kind == .depth ? nil : crop(item, mainWidth: mainWidth, mainHeight: mainHeight, rect: rect)
        }
    }

    /// 書き直した画像（CGImageDestinationAddImage のすぐあと）に補助データを付ける
    static func add(_ items: [Item], to dest: CGImageDestination) {
        for item in items {
            CGImageDestinationAddAuxiliaryDataInfo(dest, item.type, item.info as CFDictionary)
        }
    }

    private static func crop(_ item: Item, mainWidth: Int, mainHeight: Int, rect: CGRect) -> Item? {
        guard var desc = item.info[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any],
              let data = item.info[kCGImageAuxiliaryDataInfoData] as? Data,
              let w = (desc[kCGImagePropertyWidth] as? NSNumber)?.intValue,
              let h = (desc[kCGImagePropertyHeight] as? NSNumber)?.intValue,
              let rowBytes = (desc[kCGImagePropertyBytesPerRow] as? NSNumber)?.intValue,
              let format = (desc[kCGImagePropertyPixelFormat] as? NSNumber)?.uint32Value,
              let bpp = bytesPerPixel(format),
              mainWidth > 0, mainHeight > 0, w > 0, h > 0,
              data.count >= rowBytes * h else { return nil }
        let sx = Double(w) / Double(mainWidth), sy = Double(h) / Double(mainHeight)
        let x0 = max(0, min(w - 1, Int((rect.minX * sx).rounded())))
        let y0 = max(0, min(h - 1, Int((rect.minY * sy).rounded())))
        let x1 = max(x0 + 1, min(w, Int((rect.maxX * sx).rounded())))
        let y1 = max(y0 + 1, min(h, Int((rect.maxY * sy).rounded())))
        let cw = x1 - x0, ch = y1 - y0
        let outRow = cw * bpp
        var out = Data(count: outRow * ch)
        out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { srcBytes in
                for row in 0..<ch {
                    let from = (y0 + row) * rowBytes + x0 * bpp
                    dst.baseAddress!.advanced(by: row * outRow)
                        .copyMemory(from: srcBytes.baseAddress!.advanced(by: from), byteCount: outRow)
                }
            }
        }
        desc[kCGImagePropertyWidth] = cw
        desc[kCGImagePropertyHeight] = ch
        desc[kCGImagePropertyBytesPerRow] = outRow
        var info = item.info
        info[kCGImageAuxiliaryDataInfoData] = out
        info[kCGImageAuxiliaryDataInfoDataDescription] = desc
        return Item(type: item.type, kind: item.kind, info: info)
    }

    /// 1 画素のバイト数。1 画素ずつ番地が付く形式（ブロックが 1×1、面が 1 つ、8 の倍数のビット）だけ
    private static func bytesPerPixel(_ format: OSType) -> Int? {
        guard let d = CVPixelFormatDescriptionCreateWithPixelFormatType(nil, format) as? [CFString: Any],
              d[kCVPixelFormatPlanes] == nil,
              let bits = (d[kCVPixelFormatBitsPerBlock] as? NSNumber)?.intValue, bits > 0, bits % 8 == 0 else { return nil }
        let bw = (d[kCVPixelFormatBlockWidth] as? NSNumber)?.intValue ?? 1
        let bh = (d[kCVPixelFormatBlockHeight] as? NSNumber)?.intValue ?? 1
        guard bw == 1, bh == 1 else { return nil }
        return bits / 8
    }
}

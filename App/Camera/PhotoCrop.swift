import CoreGraphics
import Foundation
import ImageIO

/// 縦横比（F14）：撮った写真の中央を切り抜いて、同じ形式（HEIF など）で書き直す。
/// 画素の向きは変えず、向きの情報（Orientation）をそのまま残すので、写真アプリで見たときの向きは元と同じ。
/// 撮影情報（Exif など）は元のものを引き継ぎ、寸法だけ直す。
/// 元の画像に付いている HDR のゲインマップ・マット（補助データ）は同じ範囲を切り抜いて引き継ぐ（F49。PhotoAux）。
/// 奥行き・視差は引き継がない（校正値が切り抜く前の画角のままになるため）。
enum PhotoCrop {
    /// 切り抜いた画像のデータ。切り抜く必要がない（もう同じ比）ときは元のデータを返す。読めなければ nil
    static func crop(_ data: Data, to aspect: AspectRatio) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let w = image.width, h = image.height
        guard let rect = cropRect(width: w, height: h, aspect: aspect) else { return data }
        guard let cropped = image.cropping(to: rect) else { return nil }

        props[kCGImagePropertyPixelWidth] = cropped.width
        props[kCGImagePropertyPixelHeight] = cropped.height
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cropped.width
            exif[kCGImagePropertyExifPixelYDimension] = cropped.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cropped, props as CFDictionary)
        let aux = PhotoAux.read(src, keep: [.gainMap, .matte])
        PhotoAux.add(PhotoAux.cropped(aux, mainWidth: w, mainHeight: h, rect: rect), to: dest)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// 中央を切り抜く範囲（画素の座標）。長い辺と短い辺の比で決めるので、画素の向き（縦・横）は問わない。
    /// もう同じ比なら nil
    static func cropRect(width w: Int, height h: Int, aspect: AspectRatio) -> CGRect? {
        let long = Double(max(w, h)), short = Double(min(w, h))
        let want = aspect.shortOverLong
        let have = short / long
        var cl = long, cs = short
        if abs(have - want) < 0.002 { return nil }
        if have > want {
            // 今のほうが正方形に近い：短い辺を削る
            cs = (long * want).rounded()
        } else {
            // 今のほうが細長い：長い辺を削る
            cl = (short / want).rounded()
        }
        let cw = w >= h ? cl : cs
        let ch = w >= h ? cs : cl
        return CGRect(x: ((Double(w) - cw) / 2).rounded(.down), y: ((Double(h) - ch) / 2).rounded(.down), width: cw, height: ch)
    }
}

import AVFoundation
import CoreGraphics

/// 同時撮影（F16・F48・F68）で、1 つずつのカメラのピント・明るさ・拡大を操作する。
/// ふつうのカメラは CaptureEngine が受け持つ。ここのものは、どれもセッションのキューの上で呼ぶ
enum LensControl {
    /// 拡大の上限（そのカメラの画角に対する倍率）。受け取るコマが小さいので、これより先は粗くなるだけ
    static let maxZoom: Double = 8

    /// 届いたコマの大きさと、鏡になっているか
    struct Raw {
        let size: CGSize
        let mirrored: Bool
    }

    /// 画に出ている所（左上が原点の 0〜1）を、ピントを合わせる座標（focusPointOfInterest）にする。
    /// 画には、縦にしたコマの中央を aspect（幅 ÷ 高さ）で切り抜いた所が出ている。向きと鏡は出力に換算させる
    /// https://developer.apple.com/documentation/avfoundation/avcaptureoutput/metadataoutputrectconverted(fromoutputrect:)
    static func devicePoint(_ p: CGPoint, aspect: CGFloat, raw: Raw, front: Bool, output: AVCaptureOutput) -> CGPoint {
        let landscape = raw.size.width > raw.size.height
        let w = landscape ? raw.size.height : raw.size.width
        let h = landscape ? raw.size.width : raw.size.height
        guard w > 0, h > 0, aspect > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let crop = w / h > aspect ? CGSize(width: h * aspect, height: h) : CGSize(width: w, height: w / aspect)
        // 縦のコマの全体に対する 0〜1
        let u = CGPoint(x: 0.5 + (p.x - 0.5) * crop.width / w, y: 0.5 + (p.y - 0.5) * crop.height / h)
        if landscape {
            // 回さずに横長のまま届いたコマ（DualCamera.upright がこちらで縦にしている）。
            // 後ろは時計回り、前は鏡を戻してから反時計回りの逆をたどる
            guard front else { return clamp(CGPoint(x: u.y, y: 1 - u.x)) }
            let x = raw.mirrored ? 1 - u.x : u.x
            return clamp(CGPoint(x: 1 - u.y, y: x))
        }
        // 出力の座標の単位に寄らないように、全体の枠を先に求めて、その中の割合で渡す
        let all = output.outputRectConverted(fromMetadataOutputRect: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard all.width > 0, all.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let spot = CGRect(x: all.minX + all.width * u.x, y: all.minY + all.height * u.y, width: 0, height: 0)
            .insetBy(dx: -all.width * 0.005, dy: -all.height * 0.005)
        let r = output.metadataOutputRectConverted(fromOutputRect: spot)
        return clamp(CGPoint(x: r.midX, y: r.midY))
    }

    private static func clamp(_ p: CGPoint) -> CGPoint {
        guard p.x.isFinite, p.y.isFinite else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
    }

    /// その場所にピントと明るさを合わせる。被写体が変わったら中央に戻す（watch）
    static func focus(_ d: AVCaptureDevice, at p: CGPoint, watch: Bool = true) {
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            if d.isFocusPointOfInterestSupported {
                d.focusPointOfInterest = p
                if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            }
            if d.isExposurePointOfInterestSupported {
                d.exposurePointOfInterest = p
                if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            }
            d.isSubjectAreaChangeMonitoringEnabled = watch
        } catch {
            AppLog.error("同時撮影のピントを合わせられませんでした", error)
        }
    }

    /// 中央の自動に戻す
    static func resetFocus(_ d: AVCaptureDevice) {
        focus(d, at: CGPoint(x: 0.5, y: 0.5), watch: false)
    }

    /// 拡大する。当てた倍率を返す。まとめたカメラ（2 眼・3 眼）は、拡大すると中のレンズが替わるので拡大しない（nil）
    static func zoom(_ d: AVCaptureDevice, to z: Double) -> Double? {
        guard !d.isVirtualDevice else { return nil }
        let top = min(Double(d.maxAvailableVideoZoomFactor), Double(d.activeFormat.videoMaxZoomFactor), maxZoom)
        let value = min(max(z, Double(d.minAvailableVideoZoomFactor)), max(top, 1))
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            d.videoZoomFactor = CGFloat(value)
            return value
        } catch {
            AppLog.error("同時撮影の拡大を変えられませんでした", error)
            return nil
        }
    }

    /// ほかのカメラの使い方に残さない・持ち込まないように、拡大・ピント・明るさの補正を元に戻す
    static func release(_ d: AVCaptureDevice) {
        if !d.isVirtualDevice { _ = zoom(d, to: 1) }
        resetFocus(d)
        guard d.exposureTargetBias != 0 else { return }
        do {
            try d.lockForConfiguration()
            d.setExposureTargetBias(0, completionHandler: nil)
            d.unlockForConfiguration()
        } catch {
            AppLog.error("明るさの補正を元に戻せませんでした", error)
        }
    }
}

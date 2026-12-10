import AVFoundation
import SwiftUI
import UIKit

/// カメラのプレビュー。タップ・長押し・上下のなぞり・ピンチを受けて、画面の座標とカメラの座標の両方を渡す。
struct PreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    var onLayer: (AVCaptureVideoPreviewLayer) -> Void
    /// タップ（画面の座標、カメラの座標）
    var onTap: (CGPoint, CGPoint) -> Void
    /// 長押し（画面の座標、カメラの座標）
    var onLongPress: (CGPoint, CGPoint) -> Void
    /// 上下のなぞり（始まりからの縦の移動量 pt。上がマイナス）。ended で終わり。
    var onVerticalDrag: (CGFloat, Bool) -> Void
    /// ピンチ（始まりからの倍率）。ended で終わり。
    var onPinch: (CGFloat, Bool) -> Void

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.isAccessibilityElement = true
        v.accessibilityLabel = "プレビュー"
        v.accessibilityHint = "ダブルタップでピント合わせ"
        v.accessibilityTraits = .allowsDirectInteraction
        let c = context.coordinator
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let long = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.longPress(_:)))
        long.minimumPressDuration = 0.6
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = c
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        [tap, long, pan, pinch].forEach(v.addGestureRecognizer)
        DispatchQueue.main.async { onLayer(v.previewLayer) }
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PreviewView
        init(parent: PreviewView) { self.parent = parent }

        private func points(_ g: UIGestureRecognizer) -> (CGPoint, CGPoint)? {
            guard let v = g.view as? PreviewUIView else { return nil }
            let p = g.location(in: v)
            return (p, v.previewLayer.captureDevicePointConverted(fromLayerPoint: p))
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let pt = points(g) else { return }
            parent.onTap(pt.0, pt.1)
        }

        @objc func longPress(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let pt = points(g) else { return }
            parent.onLongPress(pt.0, pt.1)
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            switch g.state {
            case .changed: parent.onVerticalDrag(t.y, false)
            case .ended, .cancelled, .failed: parent.onVerticalDrag(t.y, true)
            default: break
            }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began, .changed: parent.onPinch(g.scale, false)
            case .ended, .cancelled, .failed: parent.onPinch(g.scale, true)
            default: break
            }
        }

        /// 上下のなぞりだけを明るさに使う（横の動きでは始めない）
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.y) > abs(v.x) * 1.5
        }
    }
}

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer {
        // layerClass で必ずこの型になる
        layer as! AVCaptureVideoPreviewLayer
    }
}

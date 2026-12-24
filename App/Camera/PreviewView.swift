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
    /// ピンチ（始まりからの倍率、2 本の指の真ん中の画面の座標）。ended で終わり。
    var onPinch: (CGFloat, CGPoint, Bool) -> Void
    /// カメラを組み直している（直前の画をぼかして出す）
    var switching = false
    /// 前後の切り替え（裏返す動きを付ける。「視差効果を減らす」がオンなら付けない）
    var flip = false
    var reduceMotion = false
    /// プロのあいだ（読み上げの言葉を「フォーカス」にする。docs/02 のプロの用語）
    var pro = false
    /// 触ったときに合わせるカメラ
    var touch = Touch.single

    enum Touch {
        /// 1 つのカメラ（長押しで AE/AF ロック）
        case single
        /// 同時撮影の大きい画面のカメラ（ロックはしない）
        case window
        /// 並べて出しているカメラのうち、触った画のカメラ（真ん中は画のあいだ）
        case each
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.isAccessibilityElement = true
        v.accessibilityLabel = "プレビュー"
        v.accessibilityTraits = .allowsDirectInteraction
        let c = context.coordinator
        applyAccessibility(v, c)
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let long = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.longPress(_:)))
        long.minimumPressDuration = 0.6
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = c
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        [tap, long, pan, pinch].forEach(v.addGestureRecognizer)
        c.view = v
        DispatchQueue.main.async { onLayer(v.previewLayer) }
        return v
    }

    /// 読み上げの説明と、長押しの AE/AF ロックを VoiceOver の操作でも使えるようにする（中央で固定。D2）。
    /// 同時撮影ではロックしないので、できることだけを出す
    private func applyAccessibility(_ v: PreviewUIView, _ c: Coordinator) {
        let word = pro ? "フォーカス" : "ピント"
        v.accessibilityHint = "ダブルタップで\(word)合わせ"
        let name: String? = switch touch {
        case .single: "中央で露出と\(word)を固定（AE/AF ロック）"
        case .window: "中央で\(word)を合わせる"
        case .each: nil
        }
        if v.accessibilityCustomActions?.first?.name != name {
            v.accessibilityCustomActions = name.map {
                [UIAccessibilityCustomAction(name: $0, target: c, selector: #selector(Coordinator.lockCenter(_:)))]
            }
        }
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        context.coordinator.parent = self
        applyAccessibility(uiView, context.coordinator)
        if switching != uiView.isSwitching {
            if switching {
                uiView.beginSwitch(flip: flip && !reduceMotion)
            } else {
                uiView.endSwitch()
            }
        }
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

        /// VoiceOver の操作「AE/AF ロック」：画面の中央で長押ししたのと同じ（D2）
        @objc func lockCenter(_ action: UIAccessibilityCustomAction) -> Bool {
            guard let v = view else { return false }
            let p = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
            parent.onLongPress(p, v.previewLayer.captureDevicePointConverted(fromLayerPoint: p))
            return true
        }

        /// アクセシビリティの操作に使うプレビュー（作ったときに覚える）
        weak var view: PreviewUIView?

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
            case .began, .changed: parent.onPinch(g.scale, g.location(in: g.view), false)
            case .ended, .cancelled, .failed: parent.onPinch(g.scale, g.location(in: g.view), true)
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

    /// 切り替えの間に重ねる、直前の画とぼかし
    private var cover: UIView?
    private(set) var isSwitching = false

    /// 直前の画を写し取ってぼかす。前後の切り替えでは裏返す（標準のカメラと同じ見せ方）
    func beginSwitch(flip: Bool) {
        isSwitching = true
        cover?.removeFromSuperview()
        let container = UIView(frame: bounds)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.isUserInteractionEnabled = false
        container.backgroundColor = .black
        // 画面に出ている画をそのまま写す（プレビューの層は描き直せないので、描き直さずに写す）
        if let snap = snapshotView(afterScreenUpdates: false) {
            snap.frame = container.bounds
            snap.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(snap)
        }
        let blur = UIVisualEffectView(effect: nil)
        blur.frame = container.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(blur)
        addSubview(container)
        cover = container
        if flip {
            UIView.transition(with: container, duration: 0.4, options: [.transitionFlipFromRight, .curveEaseInOut]) {
                blur.effect = UIBlurEffect(style: .dark)
            }
        } else {
            UIView.animate(withDuration: 0.18) {
                blur.effect = UIBlurEffect(style: .dark)
            }
        }
    }

    /// 新しいカメラの画が出始めるのを少し待ってから、ぼかしを消す
    func endSwitch() {
        isSwitching = false
        guard let c = cover else { return }
        cover = nil
        UIView.animate(withDuration: 0.25, delay: 0.15, options: [.curveEaseOut]) {
            c.alpha = 0
        } completion: { _ in
            c.removeFromSuperview()
        }
    }
}

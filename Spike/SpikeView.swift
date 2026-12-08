import AVFoundation
import SwiftUI
import UIKit

/// 実験用の画面。見た目は作り込まない（本実装のデザインは Phase 0.5 で決める）。
struct SpikeView: View {
    @StateObject private var lab = Lab()
    @State private var showClearConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            PreviewView(session: lab.session)
                .frame(height: 220)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if lab.busy {
                        ProgressView().padding(8).background(.thinMaterial, in: Capsule()).padding(8)
                    }
                }

            if let q = lab.questions.first {
                VStack(spacing: 8) {
                    Text("「\(q.text)」で音は鳴りましたか？").font(.headline)
                    HStack {
                        Button("鳴った") { lab.answer(q, rang: true) }
                            .buttonStyle(.borderedProminent).tint(.red)
                        Button("鳴らなかった") { lab.answer(q, rang: false) }
                            .buttonStyle(.borderedProminent).tint(.green)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(Color.yellow.opacity(0.25))
            }

            List {
                Section("条件（撮るたびにログに残ります）") {
                    Picker("SIM", selection: $lab.simState) {
                        Text("SIMあり").tag("SIMあり")
                        Text("SIMなし").tag("SIMなし")
                    }
                    .pickerStyle(.segmented)
                    Picker("マナーモード", selection: $lab.silentState) {
                        Text("マナーモード オフ").tag("マナーモード オフ")
                        Text("マナーモード オン").tag("マナーモード オン")
                    }
                    .pickerStyle(.segmented)
                    TextField("メモ（例：地域を米国に変更）", text: $lab.note)
                }

                Section("T1 写真の音") {
                    TestButton("T1a 標準の写真", lab) { lab.testPhotoDefault(suppress: false) }
                    TestButton("T1b 音を消す指定で写真", lab) { lab.testPhotoDefault(suppress: true) }
                }
                Section("T2 動画フレームを静止画に") {
                    TestButton("T2a フォーマット一覧を記録", lab) { lab.listFormats() }
                    TestButton("T2b 最大の動画フレームを保存", lab) { lab.testFrameGrab() }
                }
                Section("T3 高解像度の写真") {
                    TestButton("T3 24MP（メイン単体）", lab) { lab.testHighRes(width: 5712, height: 4284, rig: .wide) }
                    TestButton("T3 48MP（メイン単体）", lab) { lab.testHighRes(width: 8064, height: 6048, rig: .wide) }
                    TestButton("T3 24MP（トリプル）", lab) { lab.testHighRes(width: 5712, height: 4284, rig: .triple) }
                    TestButton("T3 48MP（トリプル）", lab) { lab.testHighRes(width: 8064, height: 6048, rig: .triple) }
                }
                Section("T5 音の破棄（公開資料にない方法）") {
                    TestButton("T5 12MP（メイン単体）＋音の破棄", lab) { lab.testHighRes(width: 4032, height: 3024, rig: .wide, dispose: true) }
                    TestButton("T5 48MP（メイン単体）＋音の破棄", lab) { lab.testHighRes(width: 8064, height: 6048, rig: .wide, dispose: true) }
                }
                Section("T6 Apple ProRAW") {
                    TestButton("T6 ProRAW 48MP（音の破棄なし）", lab) { lab.testHighRes(width: 8064, height: 6048, rig: .wide, raw: true) }
                    TestButton("T6 ProRAW 48MP＋音の破棄", lab) { lab.testHighRes(width: 8064, height: 6048, rig: .wide, dispose: true, raw: true) }
                    TestButton("T6 ProRAW 12MP＋音の破棄", lab) { lab.testHighRes(width: 4032, height: 3024, rig: .wide, dispose: true, raw: true) }
                }
                Section("T7 そのほかのモード") {
                    TestButton("T7a Live Photos", lab) { lab.testLivePhoto(dispose: false) }
                    TestButton("T7a Live Photos＋音の破棄", lab) { lab.testLivePhoto(dispose: true) }
                    TestButton("T7b 録画中に静止画", lab) { lab.testStillDuringRecording() }
                    TestButton("T7c 連写 48MP×5＋音の破棄", lab) { lab.testBurst() }
                    TestButton("T7d 前面カメラ・深度・ポートレートの一覧", lab) { lab.listFrontAndDepth() }
                    TestButton("T7e1 録画 4K・120fps（SDR）", lab) { lab.testVideoMode(.fourK120) }
                    TestButton("T7e2 録画 4K・120fps（HDR）", lab) { lab.testVideoMode(.fourK120HLG) }
                    TestButton("T7f 録画 スローモーション 240fps", lab) { lab.testVideoMode(.slowMo240) }
                    TestButton("T7g1 録画 ProRes・Log 4K60", lab) { lab.testVideoMode(.proResLog) }
                    TestButton("T7g2 録画 ProRes・Log 4K30", lab) { lab.testVideoMode(.proRes4K30) }
                    TestButton("T7g3 録画 Log を HEVC で 4K60", lab) { lab.testVideoMode(.logHEVC) }
                    TestButton("T7h 録画 空間ビデオ", lab) { lab.testVideoMode(.spatial) }
                }
                Section("T4 録画の音（3 秒）") {
                    TestButton("T4a MovieFileOutput", lab) { lab.testMovieFile() }
                    TestButton("T4b AssetWriter", lab) { lab.testAssetWriter() }
                }

                Section("ログ") {
                    // List の 1 行に複数のボタンを置くと、1 つ押しただけで行の全部が反応する（コピーで消えていた原因）。
                    // ボタンは 1 行に 1 つにし、行全体ではなくボタンだけが反応するようにする。
                    ShareLink(item: lab.logText) { Label("ログを書き出す", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderless)
                    Button {
                        UIPasteboard.general.string = lab.logText
                    } label: { Label("ログをコピー", systemImage: "doc.on.doc") }
                        .buttonStyle(.borderless)
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: { Label("ログを消す", systemImage: "trash") }
                        .buttonStyle(.borderless)
                        .confirmationDialog("ログを消しますか？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                            Button("消す", role: .destructive) { lab.clearLog() }
                        }
                    ForEach(Array(lab.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .onAppear { lab.start() }
    }
}

/// 実行中は押せないボタン（同時に 2 つの実験を走らせない）。
private struct TestButton: View {
    let title: String
    @ObservedObject var lab: Lab
    let action: () -> Void

    init(_ title: String, _ lab: Lab, action: @escaping () -> Void) {
        self.title = title
        self.lab = lab
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .disabled(lab.busy || !lab.questions.isEmpty)
    }
}

/// カメラのプレビュー。
struct PreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: LayerView, context: Context) {}
}

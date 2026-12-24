import AVFoundation
import CoreImage
import UIKit

/// カメラごとの同時撮影（F68）：後ろの超広角・広角・望遠と前のカメラのうち、選んだ 2〜4 つを同時に動かし、
/// 1 回のシャッターでカメラごとに 1 枚ずつ保存する。
/// AVCaptureMultiCamSession のビデオのデータ出力のコマから写真を作る（写真の出力は使わない。F48 と同じ考え方）ので、
/// シャッターの音の決まり（docs/03 §2.2 の 1108 の消し方）に頼らない。無音かどうかは実機で未確認（docs/03 の P183）。
/// 機種が「同時に使えるカメラの組み合わせ」（supportedMultiCamDeviceSets）に選んだカメラを入れていて、
/// その負荷（hardwareCost）が 1 以下に収まるときだけ使う。2026-12-19 から提出用のビルドにも出す（利用者の決定）。
/// https://developer.apple.com/documentation/avfoundation/avcapturedevice/discoverysession/supportedmulticamdevicesets
/// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost
final class QuadCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 受け取るカメラ。並びはプレビューに並べる順（選んだものだけを、この順に置く）
    enum Lens: Int, CaseIterable {
        case ultraWide, wide, tele, front

        var name: String {
            switch self {
            case .ultraWide: return "超広角"
            case .wide: return "広角"
            case .tele: return "望遠"
            case .front: return "前面"
            }
        }

        /// 使うカメラを選ぶ行の名前
        var longName: String { name + "カメラ" }

        /// 後ろのレンズの、1 本のカメラとしての種類（前は広角）
        var deviceType: AVCaptureDevice.DeviceType {
            switch self {
            case .ultraWide: return .builtInUltraWideCamera
            case .wide, .front: return .builtInWideAngleCamera
            case .tele: return .builtInTelephotoCamera
            }
        }

        var position: AVCaptureDevice.Position { self == .front ? .front : .back }
    }

    /// 選んだカメラのつなぎ方。レンズごとに、コマを出すカメラ（入力を作るカメラ）を持つ。
    /// 1 本ずつのカメラが組み合わせに入っていればそれを使い、無ければまとめたカメラ（2 眼・3 眼）の中のレンズのつなぎ口から別々に受け取る
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/ports(for:sourcedevicetype:sourcedeviceposition:)
    struct Plan: @unchecked Sendable {
        /// 使うレンズ（Lens の順）
        let lenses: [Lens]
        let sources: [Lens: AVCaptureDevice]

        /// 入力を作るカメラ（形式を当てるカメラ。まとめたカメラは 1 つの形式を中のレンズで使う）
        var devices: [AVCaptureDevice] {
            var seen = Set<ObjectIdentifier>()
            return lenses.compactMap { sources[$0] }.filter { seen.insert(ObjectIdentifier($0)).inserted }
        }

        var name: String { devices.map { QuadCamera.describe($0) }.joined(separator: "＋") }

        func device(for lens: Lens) -> AVCaptureDevice? { sources[lens] }
    }

    /// 組み合わせを調べるカメラの種類（試験の画面に出す一覧にも使う）
    private static let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera,
                      .builtInDualCamera, .builtInDualWideCamera, .builtInTripleCamera, .builtInTrueDepthCamera],
        mediaType: .video, position: .unspecified)

    /// この機種で同時に使えるカメラの組み合わせ
    static var deviceSets: [Set<AVCaptureDevice>] {
        AVCaptureMultiCamSession.isMultiCamSupported ? discovery.supportedMultiCamDeviceSets : []
    }

    /// 選べる組（2〜4 つのカメラ）。2 つから 4 つまでの 11 通り
    static let combinations: [Set<Lens>] = {
        let all = Lens.allCases
        return (1..<(1 << all.count)).map { bits in Set(all.filter { bits & (1 << $0.rawValue) != 0 }) }.filter { $0.count >= 2 }
    }()

    /// lenses を同時に使える組み合わせを探す。1 本ずつのカメラの組を先に探し、無ければまとめたカメラ（中のレンズが揃うもののうち小さいもの）＋前
    static func findPlan(_ lenses: Set<Lens>, in sets: [Set<AVCaptureDevice>]) -> Plan? {
        guard lenses.count >= 2 else { return nil }
        let order = lenses.sorted { $0.rawValue < $1.rawValue }
        func pick(_ s: Set<AVCaptureDevice>, _ t: AVCaptureDevice.DeviceType, _ p: AVCaptureDevice.Position) -> AVCaptureDevice? {
            s.first { $0.deviceType == t && $0.position == p }
        }
        for s in sets {
            var map: [Lens: AVCaptureDevice] = [:]
            for l in order {
                if let d = pick(s, l.deviceType, l.position) { map[l] = d }
            }
            if map.count == order.count { return Plan(lenses: order, sources: map) }
        }
        let back = order.filter { $0 != .front }
        guard !back.isEmpty else { return nil }
        for s in sets {
            var map: [Lens: AVCaptureDevice] = [:]
            if lenses.contains(.front) {
                guard let f = pick(s, .builtInWideAngleCamera, .front) else { continue }
                map[.front] = f
            }
            let virtual = s.filter { d in
                d.position == .back && d.isVirtualDevice
                    && back.allSatisfy { l in d.constituentDevices.contains { $0.deviceType == l.deviceType } }
            }.min { $0.constituentDevices.count < $1.constituentDevices.count }
            guard let v = virtual else { continue }
            for l in back { map[l] = v }
            return Plan(lenses: order, sources: map)
        }
        return nil
    }

    /// 起動してから最初に調べた、組ごとのつなぎ方（機種で決まるので 1 回だけ調べる）。同時に使えない組は入らない
    static let plans: [Set<Lens>: Plan] = {
        let sets = deviceSets
        var result: [Set<Lens>: Plan] = [:]
        for c in combinations {
            if let p = findPlan(c, in: sets) { result[c] = p }
        }
        return result
    }()

    /// はじめて使うときの組：4 つが使えれば 4 つ（「4 枚」を選んでいた人もこれになる）。無ければ、使える組のうちカメラが多いもの
    /// （同じ数なら広角を含むもの、次に Lens の順で前にあるもの）
    static let defaultLenses: Set<Lens>? = {
        func key(_ s: Set<Lens>) -> [Int] {
            [s.count, s.contains(.wide) ? 1 : 0] + Lens.allCases.map { s.contains($0) ? 1 : 0 }
        }
        return plans.keys.max { key($0).lexicographicallyPrecedes(key($1)) }
    }()

    private static let unfitLock = NSLock()
    nonisolated(unsafe) private static var unfitSets: Set<Set<Lens>> = []

    /// 組み合わせはあるのに、どの形式でも負荷が 1 を超えた組（このあとアプリを閉じるまで選べない）
    static func isUnfit(_ lenses: Set<Lens>) -> Bool {
        unfitLock.lock()
        defer { unfitLock.unlock() }
        return unfitSets.contains(lenses)
    }

    private static func markUnfit(_ lenses: Set<Lens>) {
        unfitLock.lock()
        unfitSets.insert(lenses)
        unfitLock.unlock()
    }

    /// 「カメラごと」を出すか（同時に使える組が 1 つでもある）
    static var isSupported: Bool { !plans.isEmpty }

    /// 組を使えるか
    enum Usable: Equatable {
        case ok
        /// 1 つ以下
        case tooFew
        /// 機種の組み合わせに無い
        case notTogether
        /// 動かしてみたら、どの形式でも負荷が 1 を超えた
        case overload

        var text: String {
            switch self {
            case .ok: return ""
            case .tooFew: return "カメラを 2 つ以上選んでください"
            case .notTogether: return "この組み合わせは、この機種では同時に使えません"
            case .overload: return "この組み合わせは、この機種では使えません"
            }
        }
    }

    static func usable(_ lenses: Set<Lens>) -> Usable {
        if lenses.count < 2 { return .tooFew }
        if plans[lenses] == nil { return .notTogether }
        if isUnfit(lenses) { return .overload }
        return .ok
    }

    /// 使うカメラの行で lens を入れる・外すことができないときの理由（できるなら nil）
    static func blockReason(toggling lens: Lens, in selection: Set<Lens>) -> String? {
        var next = selection
        if next.contains(lens) { next.remove(lens) } else { next.insert(lens) }
        let u = usable(next)
        guard u != .ok else { return nil }
        // どの組にも入らないカメラは、カメラそのものが無いか、ほかと同時に使えない
        if !selection.contains(lens) && !plans.keys.contains(where: { $0.contains(lens) }) {
            return AVCaptureDevice.default(lens.deviceType, for: .video, position: lens.position) == nil
                ? "この機種にはありません" : "この機種ではほかのカメラと同時に使えません"
        }
        return u.text
    }

    /// 受け取るコマの画素数の上限（大きい順）。いくつものカメラを同時に動かすので、1 本のときより小さい形式から始める
    /// （1920×1440 ≒ 276 万画素、1440×1080、1280×960 / 1280×720、640×480）。負荷が 1 以下に収まった最初の段を使う
    static let pixelCaps = [2_800_000, 1_600_000, 1_300_000, 350_000]
    /// フレームレート（同じ大きさで 30 が収まらなければ 15 を試す。写真なので、低くても保存の画質は変わらない）
    static let rates: [Int32] = [30, 15]

    let session = AVCaptureMultiCamSession()
    let presenter = FramePresenter()
    /// 状態が変わったとき（メインスレッド）
    var onState: (@MainActor (CameraState) -> Void)?

    private let sessionQueue = DispatchQueue(label: "shizuka.quad.session")
    private let queue = DispatchQueue(label: "shizuka.quad.frames", qos: .userInitiated, autoreleaseFrequency: .workItem)
    /// 写真の HEIF を書くキュー（C1）
    private let encodeQueue = DispatchQueue(label: "shizuka.quad.encode", qos: .userInitiated, autoreleaseFrequency: .workItem)
    /// Lens の順の出力
    private let outputs: [AVCaptureVideoDataOutput] = Lens.allCases.map { _ in AVCaptureVideoDataOutput() }
    /// いまつないでいる組（sessionQueue の上で触る）。つないでいなければ nil
    private var connected: Set<Lens>?
    private var state = CameraState()
    private var wantsRunning = false
    /// エラーのあとの動かし直しの上限。sessionQueue の上で触る
    private var restarts = RestartLimit()
    private var sessionObservers: [NSObjectProtocol] = []
    private var pressureObservation: NSKeyValueObservation?
    private var frontConnection: AVCaptureConnection?
    private var mirrorFront = true
    /// いま当てている形式と負荷（試験の画面と、docs に書く値のため。sessionQueue の上で触る）
    private(set) var fitLines: [String] = []

    /// 最後に届いたコマ（Lens の順。queue の上で触る）
    private var latest: [CIImage?] = Array(repeating: nil, count: Lens.allCases.count)
    /// いま受け取っているレンズ（Lens の順。プレビューの並びと保存する分。queue の上で触る）
    private var active: [Lens] = []
    /// 届いたコマの大きさと鏡（queue の上で触る）
    private var raw: [Lens: LensControl.Raw] = [:]

    override init() {
        super.init()
        for o in outputs {
            o.alwaysDiscardsLateVideoFrames = true
            // 4:2:0 で受け取る（BGRA の半分ほどのメモリの行き来。F48 の写真と同じ）
            o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            // 形式の大きさのまま受け取る（画面の大きさに縮めて届かないように。F48 と同じ）
            o.automaticallyConfiguresOutputBufferDimensions = false
            o.deliversPreviewSizedOutputBuffers = false
            o.setSampleBufferDelegate(self, queue: queue)
        }
        state.mode = .photo
        state.dual = true
        state.quad = true
        state.zoomPresets = []
        observeSession()
        watchSubject()
    }

    /// 中断・実行時のエラーを受けて、止まったことと理由を画面に伝え、必要なら動かし直す（DualCamera と同じ）
    private func observeSession() {
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            self.setStartError(error)
            let reset = error?.code == .mediaServicesWereReset
            self.sessionQueue.async {
                // 止まる前のコマを写真にしない
                if !self.session.isRunning { self.forgetFrames() }
                // アプリが使っているときは動かし直す（続けて失敗するときは RestartLimit の回数まで）
                var gaveUp = false
                if self.wantsRunning, !self.session.isRunning {
                    if self.restarts.allow() {
                        self.session.startRunning()
                        self.restarts.done()
                    } else {
                        gaveUp = true
                    }
                }
                self.state.running = self.session.isRunning
                if !reset || gaveUp, self.wantsRunning, !self.session.isRunning { self.state.interruption = CaptureEngine.runtimeStopText }
                self.publish()
            }
        })
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
            let why = raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)).flatMap(CaptureEngine.interruptionText)
            self.sessionQueue.async {
                self.forgetFrames()
                self.state.running = false
                self.state.interruption = why
                self.publish()
            }
        })
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.sessionQueue.async {
                if !self.wantsRunning {
                    // 中断のあいだに使うのをやめた：システムが動かし直していても止める（ほかのセッションとカメラを取り合わない）
                    self.session.stopRunning()
                } else if !self.session.isRunning {
                    self.session.startRunning()
                }
                self.state.running = self.session.isRunning
                self.state.interruption = nil
                self.publish()
            }
        })
    }

    /// タップでピントを合わせた所から被写体が変わったら、中央の自動に戻す
    private func watchSubject() {
        sessionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let self, let dev = note.object as? AVCaptureDevice else { return }
            self.sessionQueue.async {
                guard self.session.isRunning, let connected = self.connected,
                      Self.plans[connected]?.devices.contains(dev) == true else { return }
                LensControl.resetFocus(dev)
            }
        })
    }

    /// 状態を画面へ送る。メインキューに順に積む（DualCamera と同じ。B15）
    private func publish() {
        let s = state
        let cb = onState
        DispatchQueue.main.async {
            MainActor.assumeIsolated { cb?(s) }
        }
    }

    // MARK: - 開始・停止

    /// lenses のカメラで動かす（動いていて組が違えば、止めてからつなぎ直す）。mirrorFront は前のカメラを鏡のまま保存するか（F37）。
    /// 失敗したら理由の文を返す（メインスレッド）。
    /// ほかのセッション（ふつうのカメラ・前後同時）が同じカメラの形式を変えていることがあるので、動かすたびに形式を当て直す
    func start(lenses: Set<Lens>, mirrorFront: Bool, failed: @escaping @MainActor (String) -> Void) {
        sessionQueue.async {
            self.wantsRunning = true
            self.mirrorFront = mirrorFront
            if let why = self.prepare(lenses) {
                self.wantsRunning = false
                Task { @MainActor in failed(why) }
                return
            }
            if !self.session.isRunning { self.startWithFallback() }
            // 熱いあいだは下げたフレームレートのまま
            self.applyFrameRate()
            self.state.running = self.session.isRunning
            if self.session.isRunning {
                self.state.interruption = nil
                self.knownSteps[lenses] = self.step
            }
            self.publish()
            // 電話などでカメラを使えないだけなら、失敗にしない（中断が終わったら動かし直す。observeSession）
            if !self.session.isRunning, !self.session.isInterrupted {
                self.wantsRunning = false
                self.knownSteps[lenses] = nil
                let why = "選んだカメラを同時に動かせませんでした" + self.startErrorNote()
                Task { @MainActor in failed(why) }
            }
        }
    }

    /// 動かす。始まらなければ、負荷が収まった次に軽い段に替えて動かし直す（sessionQueue の上で。DualCamera と同じ）
    private func startWithFallback() {
        setStartError(nil)
        session.startRunning()
        guard let lenses = connected, let plan = Self.plans[lenses] else { return }
        while !session.isRunning, !session.isInterrupted, let now = step {
            let why = startErrorNote(always: true)
            guard let next = search(plan, in: Self.steps.filter { $0.load < now.load }) else { return }
            AppLog.note("カメラごとの同時撮影が始まらないので軽い形式にする：\(next.text)\(why)")
            use(next, plan)
            session.startRunning()
        }
    }

    /// 最後に届いた実行時のエラー（通知は別のスレッドで届くので lock で守る）
    private let errorLock = NSLock()
    private var startError: AVError?
    private func setStartError(_ e: AVError?) {
        errorLock.lock()
        startError = e
        errorLock.unlock()
    }

    /// 始まらなかった理由の番号。確認用のビルドの知らせと、記録にだけ出す
    private func startErrorNote(always: Bool = false) -> String {
        guard always || Experimental.enabled else { return "" }
        errorLock.lock()
        let e = startError
        errorLock.unlock()
        return String(format: "（%@・負荷 %.2f／%.2f）", e.map { "エラー \($0.code.rawValue)" } ?? "エラーなし",
                      session.hardwareCost, session.systemPressureCost)
    }

    /// 止める。止まったら then を呼ぶ（メインスレッド）
    func stop(then: (@MainActor () -> Void)? = nil) {
        sessionQueue.async {
            self.wantsRunning = false
            // 中断で止まっているときも呼ぶ（呼ばないと、中断が終わったときにシステムが動かし直す。DualCamera と同じ）
            self.session.stopRunning()
            self.releaseLenses()
            self.forgetFrames()
            self.state.running = false
            self.publish()
            if let then { Task { @MainActor in then() } }
        }
    }

    /// 持っているコマを捨てる（止まる前のコマを写真にしない。カメラのバッファーも返す）
    private func forgetFrames() {
        queue.async { self.latest = Array(repeating: nil, count: Lens.allCases.count) }
    }

    // MARK: - 1 つずつのカメラのピントと拡大

    /// 画に出ている所（0〜1）にピントと明るさを合わせる。aspect は画に出ている所の幅 ÷ 高さ
    func focus(_ lens: Lens, at p: CGPoint, aspect: CGFloat) {
        queue.async {
            guard let raw = self.raw[lens] else { return }
            self.sessionQueue.async {
                guard let (dev, out) = self.control(lens) else { return }
                LensControl.focus(dev, at: LensControl.devicePoint(p, aspect: aspect, raw: raw, front: lens == .front, output: out))
            }
        }
    }

    private let zooms = LatestValues<Lens, Double>()

    /// 拡大する（続けて届いたら最後の値だけを当てる）。このカメラでは拡大できなければ refused を呼ぶ（メインスレッド）
    func setZoom(_ lens: Lens, to z: Double, refused: @escaping @MainActor () -> Void) {
        guard zooms.put(lens, z) else { return }
        sessionQueue.async {
            guard let latest = self.zooms.take(lens), let (dev, _) = self.control(lens) else { return }
            guard let now = LensControl.zoom(dev, to: latest) else {
                Task { @MainActor in refused() }
                return
            }
            self.state.lensZoom[lens] = now > 1.01 ? now : nil
            self.publish()
        }
    }

    /// 操作するカメラと出力（sessionQueue の上で）
    private func control(_ lens: Lens) -> (AVCaptureDevice, AVCaptureOutput)? {
        guard session.isRunning, let connected, let dev = Self.plans[connected]?.device(for: lens) else { return nil }
        return (dev, outputs[lens.rawValue])
    }

    /// つないでいるカメラの拡大とピントを元に戻す（sessionQueue の上で）
    private func releaseLenses() {
        guard let connected, let plan = Self.plans[connected] else { return }
        plan.devices.forEach(LensControl.release)
        state.lensZoom = [:]
    }

    /// 試験の画面（プロの試験）から：同時に使える組を 1 つずつつないで形式を当て、負荷を読む（動かさない）。結果の行を返す（メインスレッド）
    func probe(_ done: @escaping @MainActor ([String]) -> Void) {
        sessionQueue.async {
            var lines: [String] = []
            let sets = QuadCamera.combinations.filter { QuadCamera.plans[$0] != nil }
                .sorted { a, b in a.count != b.count ? a.count > b.count : Self.label(a) < Self.label(b) }
            for lenses in sets {
                lines.append("■ \(Self.label(lenses))")
                self.knownSteps[lenses] = nil
                if let why = self.prepare(lenses, logAll: true) { lines.append("つなげませんでした：\(why)") }
                lines += self.fitLines
            }
            // 試験のあとは何もつながない（本体のカメラが同じカメラを使えるように）
            self.session.beginConfiguration()
            self.disconnect()
            self.session.commitConfiguration()
            let result = lines
            Task { @MainActor in done(result) }
        }
    }

    /// 組の名前（「超広角・広角・前」）
    static func label(_ lenses: Set<Lens>) -> String {
        lenses.sorted { $0.rawValue < $1.rawValue }.map(\.name).joined(separator: "・")
    }

    /// lenses の組をつなぎ（違う組がつないであれば外してから）、形式を当てる（sessionQueue の上で）。できなければ理由。
    /// logAll は、使わない段の負荷も全部読む（試験の画面）
    private func prepare(_ lenses: Set<Lens>, logAll: Bool = false) -> String? {
        guard let plan = Self.plans[lenses] else { return "この機種では、選んだカメラを同時に使えません" }
        // 動いているまま入力・形式を入れ替えず、止めてから当てる
        session.stopRunning()
        releaseLenses()
        if let why = reconnect(lenses, plan) { return why }
        // ふつうのカメラで使っていた倍率・AE/AF ロック・明るさの補正を持ち込まない
        releaseLenses()
        // 負荷は、つなぎ方を確定したあとに読む
        guard fit(lenses, plan, logAll: logAll) else {
            Self.markUnfit(lenses)
            return "この組み合わせは、この機種では使えません（\(Self.label(lenses))）"
        }
        state.quadLenses = plan.lenses
        return nil
    }

    /// 組が違えばつなぎ替え、前のカメラの左右を当てて、構成を確定する（sessionQueue の上で）。できなければ理由
    private func reconnect(_ lenses: Set<Lens>, _ plan: Plan) -> String? {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if connected != lenses {
            disconnect()
            if let why = connect(plan) { return why }
            connected = lenses
            let order = plan.lenses
            queue.async {
                self.active = order
                self.latest = Array(repeating: nil, count: Lens.allCases.count)
            }
        }
        applyMirror()
        return nil
    }

    /// 使う段が決まった：保存の大きさを画面に出す
    private func use(_ s: Step, _ plan: Plan) {
        step = s
        // 縦向きで受け取るので、形式の幅と高さを入れ替えた大きさの中央 3:4 が保存の大きさ（広角のカメラ、使わなければ最初のカメラの値）
        let ref = plan.lenses.contains(.wide) ? Lens.wide : plan.lenses[0]
        if let dev = plan.device(for: ref) {
            let dim = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
            let size = DualCamera.photoBase(CGRect(x: 0, y: 0, width: Int(dim.height), height: Int(dim.width))).size
            state.photoWidth = Int32(size.width)
            state.photoHeight = Int32(size.height)
        }
    }

    /// つないでいる入力・出力・つなぎを全部外す（sessionQueue の上で、構成の変更のあいだに呼ぶ）
    private func disconnect() {
        for c in session.connections { session.removeConnection(c) }
        for o in session.outputs { session.removeOutput(o) }
        for i in session.inputs { session.removeInput(i) }
        frontConnection = nil
        pressureObservation = nil
        connected = nil
    }

    /// 選んだカメラの入力と出力をつなぐ（sessionQueue の上で、構成の変更のあいだに呼ぶ）。途中で失敗したら足したものを外す
    private func connect(_ plan: Plan) -> String? {
        var addedInputs: [AVCaptureInput] = []
        var addedOutputs: [AVCaptureOutput] = []
        var addedConnections: [AVCaptureConnection] = []
        func fail(_ why: String) -> String {
            for c in addedConnections { session.removeConnection(c) }
            for o in addedOutputs { session.removeOutput(o) }
            for i in addedInputs { session.removeInput(i) }
            frontConnection = nil
            pressureObservation = nil
            return why
        }
        var inputs: [ObjectIdentifier: AVCaptureDeviceInput] = [:]
        for dev in plan.devices {
            guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
                // 機種が返すカメラの名前（英語）は記録にだけ残し、画面はレンズの名前で伝える
                AppLog.note("カメラごと：\(dev.localizedName) の入力を足せなかった")
                let lens = plan.lenses.first { plan.device(for: $0) === dev }
                return fail("\(lens?.name ?? "一部")のカメラをつなげませんでした")
            }
            session.addInputWithNoConnections(input)
            addedInputs.append(input)
            inputs[ObjectIdentifier(dev)] = input
        }
        for lens in plan.lenses {
            let out = outputs[lens.rawValue]
            guard let dev = plan.device(for: lens), let input = inputs[ObjectIdentifier(dev)], session.canAddOutput(out) else {
                return fail("\(lens.longName)をつなげませんでした")
            }
            session.addOutputWithNoConnections(out)
            addedOutputs.append(out)
            // まとめたカメラでは、中のレンズごとのつなぎ口（ポート）を選ぶ。1 本のカメラでは、そのカメラのつなぎ口
            guard let port = input.ports(for: .video, sourceDeviceType: lens.deviceType, sourceDevicePosition: lens.position).first else {
                return fail("\(lens.longName)を使えませんでした")
            }
            let conn = AVCaptureConnection(inputPorts: [port], output: out)
            guard session.canAddConnection(conn) else { return fail("\(lens.longName)をつなげませんでした") }
            session.addConnection(conn)
            addedConnections.append(conn)
            // 縦向きで受け取る
            if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            if conn.isVideoMirroringSupported { conn.automaticallyAdjustsVideoMirroring = false }
            if lens == .front { frontConnection = conn }
        }
        // 熱の状態は後ろのカメラ（無ければ前）で見る（同じ端末の状態なので、どれか 1 つでよい）
        if let watch = plan.devices.first(where: { $0.position == .back }) ?? plan.devices.first {
            observePressure(watch)
        }
        return nil
    }

    /// 前のカメラの左右（F37「鏡のまま保存」）を当てる（構成の変更のあいだに呼ぶ）
    private func applyMirror() {
        if let c = frontConnection, c.isVideoMirroringSupported, c.isVideoMirrored != mirrorFront {
            c.isVideoMirrored = mirrorFront
        }
    }

    /// 端末の熱の状態を見る。熱いあいだは画面の注意を出し（state.hot）、フレームレートを下げる（冷めたら戻す）
    private func observePressure(_ device: AVCaptureDevice) {
        pressureObservation = device.observe(\.systemPressureState, options: [.initial, .new]) { [weak self] d, _ in
            let level = d.systemPressureState.level
            let hot = level == .serious || level == .critical || level == .shutdown
            guard let self else { return }
            self.sessionQueue.async {
                guard self.state.hot != hot else { return }
                self.state.hot = hot
                // 止めたあとは当てない（同じカメラを、ふつうのカメラが使っている）。次に動かすときに start が当てる
                if self.wantsRunning { self.applyFrameRate() }
                self.publish()
            }
        }
    }

    /// つないだカメラのフレームレートを、使っている段の値にする。熱いあいだは 15fps（写真なので、画質は変わらない。sessionQueue の上で）
    private func applyFrameRate() {
        guard let step, let connected, let plan = Self.plans[connected] else { return }
        let fps = state.hot ? min(step.fps, 15) : step.fps
        let dur = CMTime(value: 1, timescale: CMTimeScale(fps))
        for d in plan.devices {
            guard d.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= Double(fps) && Double(fps) <= $0.maxFrameRate }),
                  d.activeVideoMinFrameDuration != dur || d.activeVideoMaxFrameDuration != dur else { continue }
            do {
                try d.lockForConfiguration()
                if d.isAutoVideoFrameRateEnabled { d.isAutoVideoFrameRateEnabled = false }
                d.setFixedFrameDuration(dur)
                d.unlockForConfiguration()
            } catch {
                AppLog.error("カメラごと：フレームレートを変えられませんでした", error)
            }
        }
    }

    /// 形式の段：受け取るコマの画素数の上限とフレームレート
    private struct Step {
        let cap: Int
        let fps: Int32

        /// 1 秒に受け取る画素の数（軽い順に試すときの目安）
        var load: Int { cap * Int(fps) }
        var text: String { "上限 \(cap / 10_000) 万画素・\(fps)fps" }
    }

    /// 試す段の順（大きい順。同じ大きさなら 30fps を先に）
    private static let steps: [Step] = pixelCaps.flatMap { cap in rates.map { Step(cap: cap, fps: $0) } }

    /// いま使っている段（sessionQueue の上で触る）
    private var step: Step?
    /// 前に動いた段（組ごとに覚える）。次からは探さずにこれを当てるので、すぐ始まる
    private var knownSteps: [Set<Lens>: Step] = [:]

    /// 形式を選んで当てる（sessionQueue の上で、止めてから）。どの段でも負荷が収まらなければ false
    private func fit(_ lenses: Set<Lens>, _ plan: Plan, logAll: Bool) -> Bool {
        fitLines = ["つなぎ方：\(plan.name)"]
        step = nil
        if let known = knownSteps[lenses], commit(plan, known), session.hardwareCost <= 1 {
            use(known, plan)
            return true
        }
        if logAll {
            for s in Self.steps {
                guard commit(plan, s) else {
                    fitLines.append("\(s.text)：使える形式がありません")
                    continue
                }
                fitLines.append("\(s.text)：" + costText)
            }
        }
        guard let chosen = search(plan, in: Self.steps) else {
            fitLines.append("どの形式でも hardwareCost が 1 を超えました")
            return false
        }
        use(chosen, plan)
        let warm = session.systemPressureCost > 1
        fitLines.append((warm ? "使う形式（systemPressureCost は 1 を超える。長く動かすと止まることがある）：" : "使う形式：") + formatText(plan, chosen))
        return true
    }

    /// 段を順に当てて確定し、hardwareCost と systemPressureCost がどちらも 1 以下になる最初の段を返す（当てたままにする）。
    /// 無ければ hardwareCost だけ収まる段のうち、熱の負荷がいちばん低いもの。負荷は構成を確定したあとに読む（commit）
    /// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/systempressurecost
    private func search(_ plan: Plan, in list: [Step]) -> Step? {
        var hot: (step: Step, heat: Float)?
        for s in list {
            guard commit(plan, s) else { continue }
            let heat = session.systemPressureCost
            AppLog.note("カメラごとの負荷：\(s.text) \(costText)")
            guard session.hardwareCost <= 1 else { continue }
            if heat <= 1 { return s }
            if heat < hot?.heat ?? .infinity { hot = (s, heat) }
        }
        guard let hot, commit(plan, hot.step) else { return nil }
        return hot.step
    }

    private var costText: String {
        String(format: "hardwareCost %.3f、systemPressureCost %.3f", session.hardwareCost, session.systemPressureCost)
    }

    /// 段の形式を当てて構成を確定する。負荷はこのあとに読む：確定するまでセッションの構成は変わらない（Apple の説明）
    /// https://developer.apple.com/documentation/avfoundation/avcapturesession/beginconfiguration()
    private func commit(_ plan: Plan, _ s: Step) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        return apply(plan, cap: s.cap, fps: s.fps)
    }

    /// 当てた形式（試験の画面に出す）
    private func formatText(_ plan: Plan, _ s: Step) -> String {
        plan.lenses.compactMap { lens in
            plan.device(for: lens).map { dev in
                let d = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
                return "\(lens.name) \(d.width)×\(d.height)"
            }
        }.joined(separator: "、") + "、\(s.fps)fps"
    }

    /// その段の形式をカメラごとに当てる。どれかのカメラに当てられる形式が無ければ false
    private func apply(_ plan: Plan, cap: Int, fps: Int32) -> Bool {
        var chosen: [(AVCaptureDevice, AVCaptureDevice.Format)] = []
        for dev in plan.devices {
            guard let f = Self.format(dev, cap: cap, fps: fps) else { return false }
            chosen.append((dev, f))
        }
        for (dev, f) in chosen {
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = f
                // 単独のカメラで付けたフレームレートの自動（F59）が残っていると、間隔を当てるときに例外になるので外す
                if dev.isAutoVideoFrameRateEnabled { dev.isAutoVideoFrameRateEnabled = false }
                let d = CMTime(value: 1, timescale: CMTimeScale(fps))
                dev.setFixedFrameDuration(d)
                dev.unlockForConfiguration()
            } catch {
                return false
            }
        }
        return true
    }

    /// 同時撮影に使えて、fps を出せる 8bit の 4:2:0 の形式のうち、受け取るコマが cap 画素までのもの。
    /// 4:3 を優先し、次に大きい順、同じ大きさならビニングした形式（負荷が軽い）
    private static func format(_ d: AVCaptureDevice, cap: Int, fps: Int32) -> AVCaptureDevice.Format? {
        let ok = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let t = CMFormatDescriptionGetMediaSubType(f.formatDescription)
            return f.isMultiCamSupported
                && (t == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || t == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                && Int(dim.width) * Int(dim.height) <= cap
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Float64(fps) && Float64(fps) <= $0.maxFrameRate }
        }
        func key(_ f: AVCaptureDevice.Format) -> (Int, Int, Int) {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let fourThree = Int(dim.width) * 3 == Int(dim.height) * 4 ? 1 : 0
            return (fourThree, Int(dim.width) * Int(dim.height), f.isVideoBinned ? 1 : 0)
        }
        return ok.max { key($0) < key($1) }
    }

    // MARK: - コマ

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let i = outputs.firstIndex(where: { $0 === output }), let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if let lens = Lens(rawValue: i) {
            raw[lens] = LensControl.Raw(size: CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)),
                                        mirrored: connection.isVideoMirrored)
        }
        latest[i] = DualCamera.upright(CIImage(cvPixelBuffer: pb), front: i == Lens.front.rawValue, mirrored: connection.isVideoMirrored)
        // 広角（使わなければ最初のカメラ）のコマを時計にして、並べたプレビューを作る
        let clock = active.contains(.wide) ? Lens.wide : active.first
        guard i == clock?.rawValue else { return }
        let size = presenter.layerSize
        guard size.width > 0, size.height > 0 else { return }
        // 大きいコマを描く順番待ちのあいだ持ち続けないよう、画面の大きさの写しを作ってから描く（C5 と同じ）
        presenter.present(Self.grid(latest, lenses: active, size: size), detach: true)
    }

    /// 区画の間
    static let gap: CGFloat = 2

    /// プレビューの区画（画面の座標。左上が原点）。2 つは上下に、3 つは上に 2 つ・下に 1 つ（真ん中）、4 つは 2×2
    static func cells(count: Int, size: CGSize) -> [CGRect] {
        let cw = (size.width - gap) / 2
        let ch = (size.height - gap) / 2
        func at(_ col: Int, _ row: Int) -> CGRect {
            CGRect(x: CGFloat(col) * (cw + gap), y: CGFloat(row) * (ch + gap), width: cw, height: ch)
        }
        switch count {
        case ...1: return [CGRect(origin: .zero, size: size)]
        case 2: return [CGRect(x: 0, y: 0, width: size.width, height: ch), CGRect(x: 0, y: ch + gap, width: size.width, height: ch)]
        case 3: return [at(0, 0), at(1, 0), CGRect(x: (size.width - cw) / 2, y: ch + gap, width: cw, height: ch)]
        default: return [at(0, 0), at(1, 0), at(0, 1), at(1, 1)]
        }
    }

    /// 区画の中に、保存する範囲（縦長の 3:4）を切らずに真ん中に収めた枠
    static func fitted(_ cell: CGRect) -> CGRect {
        let w = min(cell.width, cell.height * 3 / 4)
        let h = w * 4 / 3
        return CGRect(x: cell.midX - w / 2, y: cell.midY - h / 2, width: w, height: h)
    }

    /// 区画の場所の呼び名（読み上げ用。cells と同じ並び）
    static func placeNames(count: Int) -> [String] {
        switch count {
        case 2: return ["上", "下"]
        case 3: return ["左上", "右上", "下"]
        default: return ["左上", "右上", "左下", "右下"]
        }
    }

    /// 並べたプレビュー（lenses の順に cells の区画へ）。画面と同じ縦横の大きさで作り、
    /// それぞれ保存する範囲（中央 3:4）を区画の中に収めて置く（切らずに、保存されるのと同じ範囲を見せる）
    static func grid(_ images: [CIImage?], lenses: [Lens], size: CGSize) -> CIImage {
        var out = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        let places = cells(count: lenses.count, size: size)
        for (n, lens) in lenses.enumerated() where n < places.count {
            guard let image = images[lens.rawValue] else { continue }
            // Core Image は左下が原点なので、上下を返す
            let p = places[n]
            let cell = CGRect(x: p.minX, y: size.height - p.maxY, width: p.width, height: p.height)
            let base = DualCamera.photoBase(image.extent)
            let s = min(cell.width / base.width, cell.height / base.height)
            let tx = cell.midX - base.midX * s
            let ty = cell.midY - base.midY * s
            let placed = image.cropped(to: base)
                .transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: tx, y: ty)))
            out = placed.composited(over: out)
        }
        return out
    }

    // MARK: - 写真

    /// 1 枚分の結果
    struct Shot {
        let lens: Lens
        let data: Data
    }

    /// シャッター：いま受け取っているカメラの最後のコマを、それぞれ中央 3:4 で切り抜いて HEIF にする（縦横比・写り・LUT は保存の前の仕上げで当てる）。
    /// カメラの写真の出力は使わない。撮れなかったカメラ（コマが届いていない・HEIF にできない）は missing で返す
    func snapshot(_ done: @escaping @MainActor (_ shots: [Shot], _ missing: [Lens]) -> Void) {
        queue.async {
            // コマはこのキューで受け取り、HEIF に書くのは別のキューで（書くあいだのコマが落ちないように。C1）
            var crops: [(Lens, CIImage)] = []
            var missing: [Lens] = []
            for lens in self.active {
                guard let image = self.latest[lens.rawValue] else {
                    missing.append(lens)
                    continue
                }
                let base = DualCamera.photoBase(image.extent).integral.intersection(image.extent)
                let cropped = image.cropped(to: base)
                    .transformed(by: CGAffineTransform(translationX: -base.minX, y: -base.minY))
                crops.append((lens, cropped))
            }
            let context = self.presenter.context
            let lostBefore = missing
            self.encodeQueue.async {
                var shots: [Shot] = []
                var lost = lostBefore
                for (lens, image) in crops {
                    // 写り・LUT は保存の前の仕上げで当てるので、ここではカメラの色のまま Display P3 で書く（C11）。アルファなし（A10）
                    // 撮ってすぐにアプリを離れて GPU で描けないときは、CPU で描く
                    if let data = OpaqueImage.heif(image, context: context, colorSpace: FramePresenter.displayP3, orOnCPU: true) {
                        shots.append(Shot(lens: lens, data: data))
                    } else {
                        lost.append(lens)
                    }
                }
                let result = shots
                let missingNow = lost
                Task { @MainActor in done(result, missingNow) }
            }
        }
    }

    // MARK: - 試験の画面（プロの試験）に出す一覧

    /// カメラの名前（種類と位置。種類の正式な名前も添える）
    static func describe(_ d: AVCaptureDevice) -> String {
        let type: String
        switch d.deviceType {
        case .builtInUltraWideCamera: type = "超広角"
        case .builtInWideAngleCamera: type = "広角"
        case .builtInTelephotoCamera: type = "望遠"
        case .builtInDualCamera: type = "2 眼（広角＋望遠）"
        case .builtInDualWideCamera: type = "2 眼（広角＋超広角）"
        case .builtInTripleCamera: type = "3 眼"
        case .builtInTrueDepthCamera: type = "TrueDepth"
        default: type = "その他"
        }
        let position: String
        switch d.position {
        case .back: position = "後ろ"
        case .front: position = "前"
        default: position = "位置なし"
        }
        return "\(position)の\(type)（\(d.deviceType.rawValue)）"
    }

    /// 同時に使えるカメラの組み合わせと、「カメラごと」に使える組の行
    static func setLines() -> [String] {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            return ["この機種はカメラの同時使用（AVCaptureMultiCamSession）に対応していません"]
        }
        let sets = deviceSets
        var lines = ["同時に使えるカメラの組み合わせ（supportedMultiCamDeviceSets）：\(sets.count) 組"]
        for (n, s) in sets.enumerated() {
            let names = s.map { describe($0) }.sorted()
            lines.append("\(n + 1). " + names.joined(separator: "、"))
        }
        for c in combinations.sorted(by: { a, b in a.count != b.count ? a.count > b.count : label(a) < label(b) }) {
            if let plan = plans[c] {
                lines.append("\(label(c))：あり（\(plan.name)）")
            } else {
                lines.append("\(label(c))：なし")
            }
        }
        return lines
    }
}

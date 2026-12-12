import AVFoundation

/// 録音に使うマイクを選ぶ（F17）。AVAudioSession の入力（ポート）と、内蔵マイクの向き（データソース）で選ぶ。
/// 「内蔵マイク（自動）」のときは、これまでどおりカメラのセッションに音声の設定を任せる（Phase 0 で無音を確かめた構成）。
/// それ以外を選んだときだけ、アプリが音声の設定を受け持つ。
enum MicRouter {
    /// 今つながっているマイクの一覧。つないでいないマイクは出さない（F17）
    static func choices() -> [MicChoice] {
        let s = AVAudioSession.sharedInstance()
        var out: [MicChoice] = [.auto]
        for port in s.availableInputs ?? [] {
            if port.portType == .builtInMic {
                // 画面側・カメラ側を名前で選べる機種だけ
                for ds in port.dataSources ?? [] {
                    switch ds.orientation {
                    case .front?: out.append(.builtIn(dataSourceID: ds.dataSourceID.intValue, name: "内蔵（画面側）"))
                    case .back?: out.append(.builtIn(dataSourceID: ds.dataSourceID.intValue, name: "内蔵（カメラ側）"))
                    default: break
                    }
                }
            } else {
                out.append(.port(uid: port.uid, name: name(of: port)))
            }
        }
        out.append(.silent)
        return out
    }

    private static func name(of port: AVAudioSessionPortDescription) -> String {
        if supportsHighQuality(port) { return "Bluetooth（高音質）：\(port.portName)" }
        switch port.portType {
        case .bluetoothHFP: return "Bluetooth：\(port.portName)"
        case .usbAudio: return "USB：\(port.portName)"
        case .headsetMic: return "有線：\(port.portName)"
        default: return port.portName
        }
    }

    /// 保存した id から、今つながっている選択肢を探す。見つからなければ nil（外したなど）
    static func find(_ id: String) -> MicChoice? {
        choices().first { $0.id == id }
    }

    /// 内蔵マイクで録るか（内蔵（自動）・内蔵の画面側・カメラ側）。風の音を減らす（F52）は内蔵マイクだけに当てる
    static func isBuiltIn(_ c: MicChoice) -> Bool {
        switch c {
        case .auto, .builtIn: return true
        case .port, .silent: return false
        }
    }

    /// アプリが音声の設定を受け持つか（内蔵（自動）・音声なし以外）
    static func needsManualSession(_ c: MicChoice) -> Bool {
        switch c {
        case .builtIn, .port: return true
        case .auto, .silent: return false
        }
    }

    /// 入力の一覧を読める（録音できる）音声の設定にする。
    /// AirPods などを高音質のマイクとして一覧に出すため、Bluetooth の高音質（F51）を求める設定で読む（高音質は既定のモードでだけ求められる）。
    /// 失敗しても続ける（一覧に出ないマイクは find で見つからず、内蔵マイクに戻して知らせる）
    static func prepare(mix: Bool) {
        let s = AVAudioSession.sharedInstance()
        // カメラが録音の設定にしているなら触らない（動いているセッションの音声を乱さない）
        guard s.category != .playAndRecord, s.category != .record else { return }
        try? s.setCategory(.playAndRecord, mode: .default, options: options(mix: mix, highQuality: true))
    }

    /// 音声の設定の選択肢。mix は「音楽を止めずに録画」（F50）：ほかのアプリの音と混ぜる（止めない）
    /// https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/mixwithothers
    /// highQuality は Bluetooth の高音質の録音（F51。iOS 26）。対応しない機器のために allowBluetoothHFP も残す（Apple の説明どおり、高音質にできないときの代わり）。
    /// 高音質は既定のモード（.default）でだけ求められる
    /// https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/bluetoothhighqualityrecording
    private static func options(mix: Bool, highQuality: Bool) -> AVAudioSession.CategoryOptions {
        var o: AVAudioSession.CategoryOptions = [.allowBluetoothHFP]
        if highQuality { o.insert(.bluetoothHighQualityRecording) }
        // ほかのアプリの音と混ぜるときは、音を受話口ではなくスピーカーから出す（playAndRecord の既定は受話口。B6）
        // https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/defaulttospeaker
        if mix { o.formUnion([.mixWithOthers, .defaultToSpeaker]) }
        return o
    }

    /// アプリが受け持っていた音声の設定をやめる（選んだマイクでビデオを撮ったあと、ほかのモードへ移ったとき。B6）。
    /// ほかのアプリに知らせて、止めていた音楽などを戻せるようにする。失敗したら理由の文を返す
    /// https://developer.apple.com/documentation/avfaudio/avaudiosession/setactive(_:options:)
    static func release() -> String? {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return nil
        } catch {
            AppLog.error("マイクの設定を戻す", error)
            return "マイクの設定を戻せませんでした。"
        }
    }

    /// Bluetooth のマイクが高音質の録音に対応するか（F51。iOS 26）
    /// https://developer.apple.com/documentation/avfaudio/avaudiosessionportdescription/bluetoothmicrophoneextension
    private static func supportsHighQuality(_ port: AVAudioSessionPortDescription) -> Bool {
        port.bluetoothMicrophoneExtension?.highQualityRecording.isSupported == true
    }

    /// 選んだマイクを使うように音声の設定をする。失敗したら理由の文を返す
    static func apply(_ c: MicChoice, mix: Bool) -> String? {
        let s = AVAudioSession.sharedInstance()
        // 高音質に対応する Bluetooth のマイク（F51）は、既定のモードで高音質を求める。
        // ほかのマイクはいままでどおり録画のモード（.videoRecording：カメラに近い内蔵マイク・録画に合った音の処理）
        var chosenBT: AVAudioSessionPortDescription?
        if case .port(let uid, _) = c, let p = s.availableInputs?.first(where: { $0.uid == uid }), supportsHighQuality(p) {
            chosenBT = p
        }
        do {
            if needsManualSession(c) {
                if chosenBT != nil {
                    try s.setCategory(.playAndRecord, mode: .default, options: options(mix: mix, highQuality: true))
                } else {
                    try s.setCategory(.playAndRecord, mode: .videoRecording, options: options(mix: mix, highQuality: false))
                }
                try s.setActive(true)
            }
            switch c {
            case .auto, .silent:
                if s.preferredInput != nil { try s.setPreferredInput(nil) }
            case .builtIn(let id, _):
                guard let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }),
                      let ds = mic.dataSources?.first(where: { $0.dataSourceID.intValue == id }) else {
                    return "内蔵マイクを選べませんでした"
                }
                try mic.setPreferredDataSource(ds)
                try s.setPreferredInput(mic)
            case .port(let uid, _):
                // 高音質にすると、同じ機器でも入力の名前（uid）が変わることがある（未確認）ので、そのときは同じ名前の高音質の入力を使う
                guard let port = s.availableInputs?.first(where: { $0.uid == uid })
                        ?? chosenBT.flatMap({ bt in s.availableInputs?.first(where: { $0.portName == bt.portName && supportsHighQuality($0) }) }) else {
                    return "マイクが見つかりません"
                }
                try s.setPreferredInput(port)
            }
            return nil
        } catch {
            return "マイクを切り替えられませんでした"
        }
    }
}

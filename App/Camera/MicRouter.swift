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

    /// アプリが音声の設定を受け持つか（内蔵（自動）・音声なし以外）
    static func needsManualSession(_ c: MicChoice) -> Bool {
        switch c {
        case .builtIn, .port: return true
        case .auto, .silent: return false
        }
    }

    /// 入力の一覧を読める（録音できる）音声の設定にする
    /// 失敗しても続ける（一覧に出ないマイクは find で見つからず、内蔵マイクに戻して知らせる）
    static func prepare() {
        let s = AVAudioSession.sharedInstance()
        // カメラが録音の設定にしているなら触らない（動いているセッションの音声を乱さない）
        guard s.category != .playAndRecord, s.category != .record else { return }
        try? s.setCategory(.playAndRecord, mode: .videoRecording, options: [.allowBluetoothHFP])
    }

    /// 選んだマイクを使うように音声の設定をする。失敗したら理由の文を返す
    static func apply(_ c: MicChoice) -> String? {
        let s = AVAudioSession.sharedInstance()
        do {
            if needsManualSession(c) {
                try s.setCategory(.playAndRecord, mode: .videoRecording, options: [.allowBluetoothHFP])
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
                guard let port = s.availableInputs?.first(where: { $0.uid == uid }) else {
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

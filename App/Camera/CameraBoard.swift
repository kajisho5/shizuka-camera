import Observation

/// カメラの状態（CameraState）を、項目ごとに画面へ知らせる入れ物。`cam.recording` のように、状態の項目をそのまま読む。
///
/// 状態は毎回まるごと届く。@Observable の値にそのまま入れると、倍率が少し変わっただけで cam を読む画面がすべて作り直しになる
/// （2026-12-24 に手元で確かめた）。ここでは、読まれたことのある項目だけを前と比べ、変わった項目を読んでいる画面にだけ知らせる。
/// 項目を足すときに、ここを直す必要はない。
@MainActor
@dynamicMemberLookup
final class CameraBoard: Observable {
    private(set) var state = CameraState()
    private var fields: [PartialKeyPath<CameraState>: Field] = [:]
    private let registrar = ObservationRegistrar()

    subscript<T: Equatable>(dynamicMember path: KeyPath<CameraState, T> & Sendable) -> T {
        let field: TypedField<T>
        if let known = fields[path] {
            // 同じ項目の T はいつも同じなので、確かめずに使う
            field = unsafeDowncast(known, to: TypedField<T>.self)
        } else {
            field = TypedField(path, own: \CameraBoard.[dynamicMember: path])
            fields[path] = field
        }
        registrar.access(self, keyPath: field.own)
        return state[keyPath: path]
    }

    /// 新しい状態に替える
    func set(_ new: CameraState) {
        let old = state
        guard old != new else { return }
        let changed = fields.values.filter { $0.changed(old, new) }
        for f in changed { f.willSet(self, registrar) }
        state = new
        for f in changed { f.didSet(self, registrar) }
    }

    /// 読まれたことのある項目（型ごとの比べ方と知らせ方）
    private class Field {
        func changed(_ a: CameraState, _ b: CameraState) -> Bool { false }
        func willSet(_ board: CameraBoard, _ r: ObservationRegistrar) {}
        func didSet(_ board: CameraBoard, _ r: ObservationRegistrar) {}
    }

    private final class TypedField<T: Equatable>: Field {
        let path: KeyPath<CameraState, T>
        let own: KeyPath<CameraBoard, T>

        init(_ path: KeyPath<CameraState, T> & Sendable, own: KeyPath<CameraBoard, T>) {
            self.path = path
            self.own = own
        }

        override func changed(_ a: CameraState, _ b: CameraState) -> Bool { a[keyPath: path] != b[keyPath: path] }
        override func willSet(_ board: CameraBoard, _ r: ObservationRegistrar) { r.willSet(board, keyPath: own) }
        override func didSet(_ board: CameraBoard, _ r: ObservationRegistrar) { r.didSet(board, keyPath: own) }
    }
}

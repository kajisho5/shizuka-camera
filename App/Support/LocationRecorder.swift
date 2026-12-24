import CoreLocation
import Observation

/// 撮影場所の記録（docs/03 §6、F11）。設定「撮影場所を記録」がオンで、位置情報の許可があるときだけ場所を追う。
/// 許可を求めるのは、設定でオンにしたとき（design-spec の S-07）。場所は端末の中の写真に付けるだけで、外へは送らない。
@MainActor
@Observable
final class LocationRecorder: NSObject, CLLocationManagerDelegate {
    private(set) var status: CLAuthorizationStatus
    /// 直近に届いた場所（画面には出さないので観察しない）
    @ObservationIgnored private var latest: CLLocation?
    @ObservationIgnored private let manager = CLLocationManager()
    /// 場所を追ってほしいか（設定がオンで、カメラが動いている）
    @ObservationIgnored private var wanted = false

    var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var denied: Bool { status == .denied || status == .restricted }

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        // 撮影場所として十分な細かさ。いちばん細かい設定より電池を使わない
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        // 動いていなくても届くようにする（動いた距離で間引かない・途中で休ませない）。間引くと、同じ場所で撮り続けたときに
        // 最後の値が 2 分より古くなって、場所が付かなくなる。追うのはカメラが動いているあいだだけ
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// まだ決まっていなければ、使っている間の許可を求める（システムのダイアログ）
    func requestIfNeeded() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func setActive(_ on: Bool) {
        wanted = on
        apply()
    }

    /// 撮った写真・ビデオに付ける場所。2 分より古いものは今の場所と違うかもしれないので付けない
    var current: CLLocation? {
        guard allowed, let l = latest, -l.timestamp.timeIntervalSinceNow < 120 else { return nil }
        return l
    }

    private func apply() {
        if wanted && allowed {
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
            latest = nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        MainActor.assumeIsolated {
            status = s
            apply()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        MainActor.assumeIsolated { latest = l }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // 場所がまだ分からない（屋内など）ときも届く。撮影は続け、場所を付けないだけにする
    }
}

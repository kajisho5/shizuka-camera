import UIKit
import XCTest

/// 画面を実際に触って、見た目を画像に残す（CI の ui-review だけ。アプリには入らない）。
/// シミュレータにはカメラが無いので、場面 9（App/Support/StoreDemo.swift）で、決めた状態の画面を出す
final class UIReview: XCTestCase {
    private let env = ProcessInfo.processInfo.environment

    override func setUp() {
        continueAfterFailure = true
    }

    /// 設定を起動の引数で決めて開く。書かなかった設定は、いつも同じ値にする
    private func open(_ settings: [String: String] = [:], review: [String] = []) -> XCUIApplication {
        var all = ["camera.mode": "photo", "camera.front": "NO", "camera.photoResolution": "24", "camera.aspect": "4:3",
                   "camera.raw": "NO", "camera.burst": "NO", "camera.night": "NO", "camera.longExposure": "NO", "camera.bestShot": "NO",
                   "camera.panorama": "NO", "camera.allLenses": "NO", "camera.portrait": "NO", "camera.dual": "NO", "camera.dualPhoto": "NO",
                   "camera.videoKind": "normal", "camera.timer": "0", "camera.pro": "NO", "settings.level": "NO", "camera.torch": "NO",
                   "camera.mic": "auto", "camera.lookBody": ""]
        all.merge(settings) { $1 }
        let app = XCUIApplication()
        app.launchArguments = ["-storeScene", "9", "-storeImage", env["DEMO_IMAGE"] ?? ""] + review
            + all.sorted { $0.key < $1.key }.flatMap { ["-" + $0.key, $0.value] }
        app.launch()
        XCTAssertTrue(app.buttons["記録形式"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func shot(_ name: String, wait: Double = 0.9) {
        Thread.sleep(forTimeInterval: wait)
        let device = UIDevice.current.name.replacingOccurrences(of: " ", with: "-")
        let dir = URL(fileURLWithPath: env["SHOTS_DIR"] ?? NSTemporaryDirectory()).appendingPathComponent(device)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
        } catch {
            XCTFail("\(name) を書けなかった: \(error)")
        }
    }

    /// 開いている一覧の行（名前の下に説明が付くので、始まりの文字で探す）
    private func row(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func choose(_ app: XCUIApplication, _ button: String, _ name: String) {
        let b = app.buttons[button]
        XCTAssertTrue(b.wait(for: \.isHittable, toEqual: true, timeout: 5), "\(button) のボタンを押せない")
        b.tap()
        let r = row(app, name)
        XCTAssertTrue(r.waitForExistence(timeout: 5), "\(name) の行が無い")
        r.tap()
    }

    /// 狭い画面では「…」のメニューを開く。広い画面（Pro Max）ではボタンが並んでいるので、その名前のボタンを押す（薄いときは理由が出る）
    private func more(_ app: XCUIApplication, wide name: String) {
        let menu = app.buttons["タイマー・同時・ライト"]
        (menu.exists ? menu : app.buttons[name]).tap()
    }

    /// 一覧の外を押して閉じる。閉じ終わるまで（その行が消えるまで）待つ
    private func closeMenu(_ app: XCUIApplication, with name: String) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)).tap()
        XCTAssertTrue(row(app, name).wait(for: \.exists, toEqual: false, timeout: 5), "一覧が閉じない")
    }

    // MARK: - 案1：撮影方法のボタン

    func test1ShootingStyle() {
        let app = open()
        shot("1a-photo")
        app.buttons["撮影方法"].tap()
        shot("1b-menu")
        closeMenu(app, with: "ナイトモード")
        for (name, file) in [("連写", "1c-burst"), ("ナイトモード", "1d-night"), ("ベストショット", "1e-best"), ("長時間露光", "1f-long")] {
            choose(app, "撮影方法", name)
            shot(file, wait: 1.5)
        }
        // 長時間露光のあいだは、一覧に長さの行が付く
        app.buttons["撮影方法"].tap()
        shot("1g-long-menu")
        closeMenu(app, with: "ナイトモード")
        choose(app, "撮影方法", "1 枚")
        shot("1h-back")
        // ボタンが消えていない（「…」のメニューが選んだあとに消えた不具合と同じことが起きないか）
        XCTAssertTrue(app.buttons["撮影方法"].isHittable)
    }

    func test2FrontAndPanorama() {
        var app = open(["camera.front": "YES"])
        app.buttons["撮影方法"].tap()
        shot("2a-front-menu")
        closeMenu(app, with: "ナイトモード")
        more(app, wide: "ライト")
        shot("2b-front-more")
        app = open(["camera.panorama": "YES"])
        shot("2c-panorama")
        app.buttons["縦横比"].tap()
        shot("2d-panorama-aspect")
        more(app, wide: "タイマー")
        shot("2e-panorama-more")
    }

    func test3Video() {
        var app = open(["camera.mode": "video"])
        shot("3a-video")
        app.buttons["ビデオの種類"].tap()
        shot("3b-video-menu")
        app = open(["camera.mode": "video", "camera.front": "YES"])
        more(app, wide: "ライト")
        shot("3c-video-front-more")
        app = open(["camera.mode": "video", "camera.videoKind": "slow"])
        shot("3d-slow")
        app.buttons["カメラを切り替え"].tap()
        shot("3e-slow-flip")
        app = open(["camera.mode": "video", "camera.dual": "YES"])
        shot("3f-video-dual")
        app.buttons["ビデオの種類"].tap()
        shot("3g-video-dual-kind")
    }

    // MARK: - 案2：使えないボタンを薄く

    func test4Dimmed() {
        var app = open(["camera.raw": "YES"])
        shot("4a-raw")
        app.buttons["縦横比"].tap()
        shot("4b-raw-aspect")
        app = open(["camera.portrait": "YES"])
        shot("4c-portrait")
        app.buttons["撮影方法"].tap()
        shot("4d-portrait-style")
        // オンのボタンが外に並んでも、縦横比のボタンが残るか
        _ = open(["camera.timer": "3", "camera.dualPhoto": "YES"])
        shot("4e-timer-dual")
        _ = open(["camera.timer": "3"])
        shot("4f-timer")
    }

    // MARK: - 案3：横に持ったときの知らせ

    func test5Turned() {
        for (angle, name) in [("0", "5a-left"), ("180", "5b-right")] {
            // ProRAW では縦横比のボタンが薄くなり、押すと理由の知らせが出る。ロック中の知らせと 2 つ並ぶ
            let app = open(["camera.raw": "YES"], review: ["-reviewAngle", angle, "-reviewLocked", "1"])
            shot(name)
            app.buttons["縦横比"].tap()
            shot(name + "-notice")
        }
        _ = open(review: ["-reviewAngle", "0", "-reviewFailure", "写真を保存できませんでした。空き容量を確かめてください", "-reviewLocked", "1"])
        shot("5c-failure")
        _ = open(review: ["-reviewAngle", "0", "-reviewCode", "1"])
        shot("5d-code")
        _ = open(["camera.mode": "video"], review: ["-reviewAngle", "0", "-reviewLocked", "1"])
        shot("5e-video")
        _ = open(review: ["-reviewLocked", "1"])
        shot("5f-upright")
    }

    // MARK: - 記録形式のシート

    func test6FormatSheet() {
        let cases: [(name: String, settings: [String: String])] = [
            ("6a-photo", [:]),
            ("6b-night", ["camera.night": "YES"]),
            ("6c-dual", ["camera.dualPhoto": "YES"]),
            ("6d-video", ["camera.mode": "video"]),
            ("6e-slow", ["camera.mode": "video", "camera.videoKind": "slow"])
        ]
        for c in cases {
            let app = open(c.settings)
            app.buttons["記録形式"].tap()
            shot(c.name, wait: 1.5)
            app.swipeUp()
            shot(c.name + "-bottom")
        }
        XCUIDevice.shared.appearance = .dark
        let app = open()
        app.buttons["記録形式"].tap()
        shot("6f-dark", wait: 1.5)
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - 上の行

    /// 文字が長くなる組み合わせでも、縦横比のボタンが残り、部品が重ならず、画面の外に出ないか
    func test7TopRow() {
        let silent = ["camera.mode": "video", "camera.mic": "none"]
        let cases: [(name: String, settings: [String: String], review: [String])] = [
            ("7a-dual", ["camera.dualPhoto": "YES"], []),
            ("7b-dual-timer", ["camera.dualPhoto": "YES", "camera.timer": "10", "camera.aspect": "16:9"], []),
            ("7c-quad-timer", ["camera.dualPhoto": "YES", "camera.timer": "3"], ["-reviewQuad", "1"]),
            ("7d-long-timer", ["camera.longExposure": "YES", "camera.timer": "3", "camera.aspect": "16:9"], []),
            ("7e-best-timer", ["camera.bestShot": "YES", "camera.timer": "3"], []),
            ("7f-film-timer", ["camera.lookBody": "filmNatural", "camera.timer": "3"], []),
            ("7g-lenses-timer", ["camera.allLenses": "YES", "camera.timer": "3"], []),
            ("7h-slow-silent", silent.merging(["camera.videoKind": "slow"]) { $1 }, []),
            ("7i-lapse-silent", silent.merging(["camera.videoKind": "timelapse"]) { $1 }, []),
            ("7j-dual-silent", silent.merging(["camera.dual": "YES"]) { $1 }, [])
        ]
        for c in cases {
            let app = open(c.settings, review: c.review)
            shot(c.name)
            checkTopRow(app, c.name)
            if c.settings["camera.mode"] != "video" {
                XCTAssertTrue(app.buttons["縦横比"].exists, "\(c.name)：縦横比のボタンが無い")
            }
        }
    }

    private func checkTopRow(_ app: XCUIApplication, _ name: String) {
        let screen = app.windows.firstMatch.frame
        var row: [(name: String, frame: CGRect)] = []
        for part in ["記録形式", "縦横比", "タイムラプスの間隔", "タイマー", "同時", "ライト", "タイマー・同時・ライト", "設定"]
        where app.buttons[part].exists {
            row.append((name: part, frame: app.buttons[part].frame))
        }
        let noMic = app.staticTexts["マイクなし。音を入れずに録画します"]
        if noMic.exists { row.append((name: "マイクなし", frame: noMic.frame)) }
        row.sort { $0.frame.minX < $1.frame.minX }
        guard let first = row.first, let last = row.last else { return XCTFail("\(name)：上の行が無い") }
        XCTAssertGreaterThanOrEqual(first.frame.minX, screen.minX, "\(name)：\(first.name) が画面の左に出ている")
        XCTAssertLessThanOrEqual(last.frame.maxX, screen.maxX, "\(name)：\(last.name) が画面の右に出ている")
        for (a, b) in zip(row, row.dropFirst()) {
            XCTAssertLessThanOrEqual(a.frame.maxX, b.frame.minX + 0.5, "\(name)：\(a.name) と \(b.name) が重なる")
        }
    }
}

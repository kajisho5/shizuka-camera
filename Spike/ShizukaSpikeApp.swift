import SwiftUI

// Phase 0 の実験アプリ。本実装ではなく、無音のまま最高解像度で撮れる方式を確かめるためのもの。
@main
struct ShizukaSpikeApp: App {
    var body: some Scene {
        WindowGroup {
            SpikeView()
        }
    }
}

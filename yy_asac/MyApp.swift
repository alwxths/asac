import SwiftUI
import Combine

// ============================================================
// 3. APP ENTRY POINT
// ============================================================

@main
struct FoundItApp: App {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @StateObject private var store = FoundItStore()

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some Scene {
        WindowGroup {
            Group {
                if store.currentUsername == nil {
                    AuthenticationView()
                } else {
                    MainTabView()
                }
            }
            .environmentObject(store)
        }
    }
}

// ============================================================
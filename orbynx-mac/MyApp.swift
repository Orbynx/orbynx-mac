import SwiftUI

@main struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .defaultSize(width: 1180, height: 800)
        .windowResizability(.contentMinSize)
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}

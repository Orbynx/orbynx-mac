import SwiftUI

@main struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .defaultSize(width: 1040, height: 700)
        .windowResizability(.contentMinSize)
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}

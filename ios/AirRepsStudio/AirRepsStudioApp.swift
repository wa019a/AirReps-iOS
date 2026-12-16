import SwiftUI

@main
struct AirRepsStudioApp: App {
    var body: some Scene {
        WindowGroup {
            StudioWebView()
                .ignoresSafeArea()
        }
    }
}

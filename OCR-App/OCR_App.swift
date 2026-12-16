import SwiftUI

@main
struct OCR_App: App {
    @State private var appModel = OCRViewModel()
    @State private var serverModel = ServerViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appModel)
                .environment(serverModel)
                .frame(minWidth: 720, minHeight: 520)
        }
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
    }
}

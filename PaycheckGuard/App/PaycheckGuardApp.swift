import SwiftUI

@main
struct PaycheckGuardApp: App {
    @StateObject private var model = AppViewModel(store: ProtectedFileWriter())

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(model)
        }
    }
}

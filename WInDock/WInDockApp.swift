import SwiftUI

@main
struct WinDockApp: App {
    @StateObject private var wm = WindowManager()

    var body: some Scene {
        MenuBarExtra("WinDock", systemImage: "square.on.square") {
            WindowListView()
                .environmentObject(wm)
        }
        .menuBarExtraStyle(.window)
    }
}


import SwiftUI

@main
struct HDEjectApp: App {
    @State private var store = DriveStore()

    var body: some Scene {
        MenuBarExtra("HD Eject", systemImage: "eject.circle") {
            PopoverView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

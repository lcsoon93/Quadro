import SwiftUI

@main
struct QuadroApp: App {
    @StateObject private var store = ProjectStore()
    @StateObject private var watch = WatchManager()

    var body: some Scene {
        WindowGroup {
            TabView {
                LibraryView()
                    .tabItem { Label("Quadranti", systemImage: "square.grid.2x2.fill") }
                WatchView()
                    .tabItem { Label("Orologio", systemImage: "applewatch") }
            }
            .environmentObject(store)
            .environmentObject(watch)
            .tint(.orange)
            .preferredColorScheme(.dark)
        }
    }
}

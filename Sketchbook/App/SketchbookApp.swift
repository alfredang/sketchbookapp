import SwiftUI

@main
struct SketchbookApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = DocumentStore()

    init() {
        #if DEBUG
        BrushContactSheet.writeIfRequested()
        StampContactSheet.writeIfRequested()
        StrokeLabSheet.writeIfRequested()
        AdjustmentContactSheet.writeIfRequested()
        SmudgeContactSheet.writeIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .tint(Theme.primary)
        }
    }
}

struct MainTabView: View {
    @State private var selection: Int = Int(ProcessInfo.processInfo.environment["SKETCH_TAB"] ?? "0") ?? 0
    @AppStorage(SettingsKey.theme) private var theme = AppTheme.light.rawValue
    var body: some View {
        TabView(selection: $selection) {
            GalleryView { selection = 3 }
                .tabItem { Label("Sketches", systemImage: "square.grid.2x2.fill") }
                .tag(0)
            TutorialsView()
                .tabItem { Label("Tutorials", systemImage: "graduationcap.fill") }
                .tag(3)
            FeedbackView()
                .tabItem { Label("Feedback", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(1)
            AboutView()
                .tabItem { Label("About", systemImage: "info.circle.fill") }
                .tag(2)
        }
        .tint(Theme.primary)
        .preferredColorScheme((AppTheme(rawValue: theme) ?? .light).colorScheme)
    }
}

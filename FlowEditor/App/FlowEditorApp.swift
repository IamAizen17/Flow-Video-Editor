import SwiftUI

@main
struct FlowEditorApp: App {
    @StateObject private var projectStore = ProjectStore()
    @StateObject private var memoryPressureMonitor = MemoryPressureMonitor.shared

    @MainActor init() {
        if let pendingFont = UserDefaults.standard.string(forKey: "flow.customization.pendingFontFamily"), !pendingFont.isEmpty {
            UserDefaults.standard.set(pendingFont, forKey: "flow.customization.fontFamily")
            UserDefaults.standard.removeObject(forKey: "flow.customization.pendingFontFamily")
        }
        FontLibraryService().reload()
        DispatchQueue.global(qos: .utility).async {
            FlowEffectPackageCatalogCache.shared.preload()
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(projectStore)
                .environmentObject(memoryPressureMonitor)
        }
    }
}

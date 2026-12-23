import SwiftUI

@main
struct FlowEditorApp: App {
    @StateObject private var projectStore = ProjectStore()
    @StateObject private var memoryPressureMonitor = MemoryPressureMonitor.shared

    init() {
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

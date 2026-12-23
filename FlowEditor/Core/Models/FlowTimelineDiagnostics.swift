import Foundation
import os

enum FlowTimelineDiagnostics {
    private static let log = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.toxxic.floweditor",
        category: "TimelineDiagnostics"
    )

    static func event(_ name: StaticString, detail: String) {
        os_signpost(.event, log: log, name: name, "%{public}@", detail as NSString)
    }
}

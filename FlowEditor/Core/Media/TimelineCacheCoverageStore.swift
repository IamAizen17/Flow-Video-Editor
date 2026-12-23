import Combine

@MainActor
final class TimelineCacheCoverageStore: ObservableObject {
    @Published var ranges: [PreviewFrameCacheRange] = []
}

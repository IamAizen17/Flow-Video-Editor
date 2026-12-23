import Foundation

struct RenderRequestIdentity: Hashable {
    let projectID: UUID
    let compositionID: UUID
    let compositionRevision: Int
    let frame: Int
    let width: Int
    let height: Int
    let colourSpace: String
    let effectStackRevision: String
}

final class RenderRequestCoordinator {
    private struct CompositionKey: Hashable {
        let projectID: UUID
        let compositionID: UUID
    }

    private let lock = NSLock()
    private var activeRequests: [UUID: RenderRequestIdentity] = [:]
    private var latestCompositionRevisions: [CompositionKey: Int] = [:]

    @discardableResult
    func begin(_ identity: RenderRequestIdentity) -> UUID {
        let id = UUID()
        let key = CompositionKey(projectID: identity.projectID, compositionID: identity.compositionID)
        lock.lock()
        let latestRevision = latestCompositionRevisions[key]
        if latestRevision == nil || identity.compositionRevision >= latestRevision! {
            latestCompositionRevisions[key] = identity.compositionRevision
            activeRequests = activeRequests.filter { _, request in
                request.projectID != identity.projectID ||
                request.compositionID != identity.compositionID ||
                request.compositionRevision == identity.compositionRevision
            }
            activeRequests[id] = identity
        }
        lock.unlock()
        return id
    }

    func isCurrent(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let identity = activeRequests[id] else { return false }
        let key = CompositionKey(projectID: identity.projectID, compositionID: identity.compositionID)
        return latestCompositionRevisions[key] == identity.compositionRevision
    }

    func identity(for id: UUID) -> RenderRequestIdentity? {
        lock.lock()
        defer { lock.unlock() }
        return activeRequests[id]
    }

    func finish(_ id: UUID) {
        lock.lock()
        activeRequests.removeValue(forKey: id)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        activeRequests.removeAll(keepingCapacity: true)
        latestCompositionRevisions.removeAll(keepingCapacity: true)
        lock.unlock()
    }
}

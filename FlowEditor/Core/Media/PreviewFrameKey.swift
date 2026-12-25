import Foundation

enum PreviewFrameOwner: Hashable, Sendable {
    case media(UUID)
    case composition(UUID, revision: Int)
}

struct PreviewFrameKey: Hashable, Sendable {
    let projectID: UUID
    let owner: PreviewFrameOwner
    let frame: Int
    let variant: String
    let width: Int
    let height: Int

    init(
        projectID: UUID,
        owner: PreviewFrameOwner,
        frame: Int,
        variant: String,
        width: Int = 0,
        height: Int = 0
    ) {
        self.projectID = projectID
        self.owner = owner
        self.frame = max(frame, 0)
        self.variant = variant
        self.width = max(width, 0)
        self.height = max(height, 0)
    }

    var stableVariantFingerprint: String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in variant.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    var storageKey: String {
        let ownerKey: String
        switch owner {
        case let .media(mediaID):
            ownerKey = "m-\(mediaID.uuidString)"
        case let .composition(compositionID, revision):
            ownerKey = "c-\(compositionID.uuidString)-r\(revision)"
        }
        return "\(projectID.uuidString)-\(ownerKey)-\(width)x\(height)-\(stableVariantFingerprint)-f\(frame)"
    }
}

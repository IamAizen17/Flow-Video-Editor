import Foundation

struct EditorPreviewSettings: Codable, Equatable {
    var quality: String = "Auto"
    var motionBlurEnabled = false
    var shutterAngle = 180.0
    var shutterPhase = -90.0
    var centerExposure = 0.0
    var samplesPerFrame = 16
    var adaptiveLimits = 1.0
    var lockCompositionScale = false
    var useVideoProxies = true
    var effectPreviewSource = "Flow Default"

    private enum CodingKeys: String, CodingKey {
        case quality, motionBlurEnabled, shutterAngle, shutterPhase, centerExposure
        case samplesPerFrame, adaptiveLimits, lockCompositionScale, useVideoProxies, effectPreviewSource
    }

    init(
        quality: String = "Auto",
        motionBlurEnabled: Bool = false,
        shutterAngle: Double = 180,
        shutterPhase: Double = -90,
        centerExposure: Double = 0,
        samplesPerFrame: Int = 16,
        adaptiveLimits: Double = 1,
        lockCompositionScale: Bool = false,
        useVideoProxies: Bool = true,
        effectPreviewSource: String = "Flow Default"
    ) {
        self.quality = quality
        self.motionBlurEnabled = motionBlurEnabled
        self.shutterAngle = shutterAngle
        self.shutterPhase = shutterPhase
        self.centerExposure = centerExposure
        self.samplesPerFrame = samplesPerFrame
        self.adaptiveLimits = adaptiveLimits
        self.lockCompositionScale = lockCompositionScale
        self.useVideoProxies = useVideoProxies
        self.effectPreviewSource = effectPreviewSource
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        quality = try values.decodeIfPresent(String.self, forKey: .quality) ?? "Auto"
        motionBlurEnabled = try values.decodeIfPresent(Bool.self, forKey: .motionBlurEnabled) ?? false
        shutterAngle = try values.decodeIfPresent(Double.self, forKey: .shutterAngle) ?? 180
        shutterPhase = try values.decodeIfPresent(Double.self, forKey: .shutterPhase) ?? -90
        centerExposure = try values.decodeIfPresent(Double.self, forKey: .centerExposure) ?? 0
        samplesPerFrame = try values.decodeIfPresent(Int.self, forKey: .samplesPerFrame) ?? 16
        adaptiveLimits = try values.decodeIfPresent(Double.self, forKey: .adaptiveLimits) ?? 1
        lockCompositionScale = try values.decodeIfPresent(Bool.self, forKey: .lockCompositionScale) ?? false
        useVideoProxies = try values.decodeIfPresent(Bool.self, forKey: .useVideoProxies) ?? true
        effectPreviewSource = try values.decodeIfPresent(String.self, forKey: .effectPreviewSource) ?? "Flow Default"
    }
}

struct EditorEditingSettings: Codable, Equatable {
    var clipSnapping = true
    var keyframeAllLayers = false
    var magneticTimeline = true
    var removeEmptyGaps = false
}

struct EditorProject: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var modifiedAt: Date
    var width: Int
    var height: Int
    var aspectPreset: String
    var isFavorite: Bool
    var isPinned: Bool
    var tags: [String]
    var frameRate: Int
    var duration: Double
    var media: [MediaAsset]
    var clips: [TimelineClip]
    var markers: [TimelineMarker]
    var compositions: [TimelineComposition]
    var rootCompositionID: UUID
    var backgroundHex: String
    var previewSettings: EditorPreviewSettings
    var editingSettings: EditorEditingSettings
    var timelineSchemaVersion: Int

    var aspectRatioLabel: String {
        let divisor = Self.gcd(width, height)
        return "\(width / divisor):\(height / divisor)"
    }

    static func make(
        name: String,
        width: Int = 1080,
        height: Int = 1080,
        frameRate: Int = 30,
        backgroundHex: String = "#090B0F",
        aspectPreset: String? = nil
    ) -> EditorProject {
        let now = Date()
        return EditorProject(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Project" : name,
            createdAt: now,
            modifiedAt: now,
            width: width,
            height: height,
            frameRate: frameRate,
            duration: 30,
            media: [],
            clips: [],
            markers: [],
            backgroundHex: backgroundHex,
            aspectPreset: aspectPreset
        )
    }

    init(
        id: UUID,
        name: String,
        createdAt: Date,
        modifiedAt: Date,
        width: Int,
        height: Int,
        frameRate: Int,
        duration: Double,
        media: [MediaAsset],
        clips: [TimelineClip] = [],
        markers: [TimelineMarker] = [],
        backgroundHex: String = "#090B0F",
        aspectPreset: String? = nil,
        isFavorite: Bool = false,
        isPinned: Bool = false,
        tags: [String] = [],
        previewSettings: EditorPreviewSettings = EditorPreviewSettings(),
        editingSettings: EditorEditingSettings = EditorEditingSettings(),
        compositions: [TimelineComposition] = [],
        rootCompositionID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.width = width
        self.height = height
        self.aspectPreset = aspectPreset ?? Self.inferredAspectPreset(width: width, height: height)
        self.isFavorite = isFavorite
        self.isPinned = isPinned
        self.tags = Array(Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        self.frameRate = frameRate
        self.duration = duration
        self.media = media
        self.clips = clips
        self.markers = markers
        self.backgroundHex = backgroundHex
        self.previewSettings = previewSettings
        self.editingSettings = editingSettings
        self.timelineSchemaVersion = 1
        let resolvedRootID = rootCompositionID ?? compositions.first?.id ?? UUID()
        self.rootCompositionID = resolvedRootID
        if compositions.isEmpty {
            self.compositions = [TimelineComposition(
                id: resolvedRootID,
                name: name,
                width: width,
                height: height,
                frameRate: frameRate,
                durationFrames: TimelineTimebase.frame(for: duration, frameRate: frameRate),
                userDurationFrames: TimelineTimebase.frame(for: duration, frameRate: frameRate)
            )]
        } else {
            self.compositions = compositions
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, modifiedAt, width, height, aspectPreset, isFavorite, isPinned, tags, frameRate, duration, media, backgroundHex
        case previewSettings, editingSettings, clips, markers, compositions, rootCompositionID, timelineSchemaVersion
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        modifiedAt = try values.decode(Date.self, forKey: .modifiedAt)
        width = try values.decodeIfPresent(Int.self, forKey: .width) ?? 1080
        height = try values.decodeIfPresent(Int.self, forKey: .height) ?? 1920
        aspectPreset = try values.decodeIfPresent(String.self, forKey: .aspectPreset) ?? Self.inferredAspectPreset(width: width, height: height)
        isFavorite = try values.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        frameRate = try values.decodeIfPresent(Int.self, forKey: .frameRate) ?? 30
        duration = try values.decodeIfPresent(Double.self, forKey: .duration) ?? 30
        media = try values.decodeIfPresent([MediaAsset].self, forKey: .media) ?? []
        clips = try values.decodeIfPresent([TimelineClip].self, forKey: .clips) ?? []
        markers = try values.decodeIfPresent([TimelineMarker].self, forKey: .markers) ?? []
        backgroundHex = try values.decodeIfPresent(String.self, forKey: .backgroundHex) ?? "#090B0F"
        previewSettings = try values.decodeIfPresent(EditorPreviewSettings.self, forKey: .previewSettings) ?? EditorPreviewSettings()
        editingSettings = try values.decodeIfPresent(EditorEditingSettings.self, forKey: .editingSettings) ?? EditorEditingSettings()
        timelineSchemaVersion = try values.decodeIfPresent(Int.self, forKey: .timelineSchemaVersion) ?? 0
        let decodedCompositions = try values.decodeIfPresent([TimelineComposition].self, forKey: .compositions) ?? []
        let resolvedRootID = try values.decodeIfPresent(UUID.self, forKey: .rootCompositionID) ?? decodedCompositions.first?.id ?? UUID()
        rootCompositionID = resolvedRootID
        if decodedCompositions.isEmpty {
            compositions = [TimelineComposition(
                id: resolvedRootID,
                name: name,
                width: width,
                height: height,
                frameRate: frameRate,
                durationFrames: TimelineTimebase.frame(for: duration, frameRate: frameRate),
                userDurationFrames: TimelineTimebase.frame(for: duration, frameRate: frameRate)
            )]
        } else {
            compositions = decodedCompositions
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(modifiedAt, forKey: .modifiedAt)
        try values.encode(width, forKey: .width)
        try values.encode(height, forKey: .height)
        try values.encode(aspectPreset, forKey: .aspectPreset)
        try values.encode(isFavorite, forKey: .isFavorite)
        try values.encode(isPinned, forKey: .isPinned)
        try values.encode(tags, forKey: .tags)
        try values.encode(frameRate, forKey: .frameRate)
        try values.encode(duration, forKey: .duration)
        try values.encode(media, forKey: .media)
        try values.encode(clips, forKey: .clips)
        try values.encode(markers, forKey: .markers)
        try values.encode(compositions, forKey: .compositions)
        try values.encode(rootCompositionID, forKey: .rootCompositionID)
        try values.encode(backgroundHex, forKey: .backgroundHex)
        try values.encode(previewSettings, forKey: .previewSettings)
        try values.encode(editingSettings, forKey: .editingSettings)
        try values.encode(max(timelineSchemaVersion, 0), forKey: .timelineSchemaVersion)
    }

    private static func inferredAspectPreset(width: Int, height: Int) -> String {
        let ratio = Double(width) / Double(max(height, 1))
        return ["16:9", "9:16", "4:5", "1:1", "4:3"].first { preset in
            let value: Double
            switch preset {
            case "16:9": value = 16.0 / 9.0
            case "9:16": value = 9.0 / 16.0
            case "4:5": value = 4.0 / 5.0
            case "4:3": value = 4.0 / 3.0
            default: value = 1
            }
            return abs(ratio - value) < 0.015
        } ?? "Custom"
    }

    private static func gcd(_ lhs: Int, _ rhs: Int) -> Int {
        var a = abs(lhs)
        var b = abs(rhs)
        while b != 0 {
            let remainder = a % b
            a = b
            b = remainder
        }
        return max(a, 1)
    }
}

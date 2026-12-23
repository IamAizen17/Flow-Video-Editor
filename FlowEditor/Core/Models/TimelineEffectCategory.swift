import Foundation

enum TimelineEffectCategory: String, CaseIterable, Identifiable, Hashable {
    case threeDChannel = "3D Channel"
    case audio = "Audio"
    case blurAndSharpen = "Blur & Sharpen"
    case borisFXMocha = "Boris FX Mocha"
    case channel = "Channel"
    case cinema4D = "CINEMA 4D"
    case colorCorrection = "Color Correction"
    case distort = "Distort"
    case generate = "Generate"
    case immersiveVideo = "Immersive Video"
    case keying = "Keying"
    case matte = "Matte"
    case noiseAndGrain = "Noise & Grain"
    case obsolete = "Obsolete"
    case perspective = "Perspective"
    case simulation = "Simulation"
    case stylize = "Stylize"
    case text = "Text"
    case time = "Time"
    case transition = "Transition"
    case utility = "Utility"

    var id: String { rawValue }

    static var colorAndLight: TimelineEffectCategory { .colorCorrection }
    static var temporal: TimelineEffectCategory { .time }
    var symbol: String {
        switch self {
        case .threeDChannel: return "cube"
        case .audio: return "waveform"
        case .blurAndSharpen: return "drop.halffull"
        case .borisFXMocha: return "viewfinder"
        case .channel: return "circle.lefthalf.filled"
        case .cinema4D: return "cube.transparent"
        case .colorCorrection: return "slider.horizontal.3"
        case .distort: return "waveform.path"
        case .generate: return "sparkles.rectangle.stack"
        case .immersiveVideo: return "view.3d"
        case .keying: return "person.crop.rectangle"
        case .matte: return "square.dashed"
        case .noiseAndGrain: return "circle.dotted"
        case .obsolete: return "archivebox"
        case .perspective: return "camera.aperture"
        case .simulation: return "water.waves"
        case .stylize: return "sparkles"
        case .text: return "textformat"
        case .time: return "clock"
        case .transition: return "arrow.left.arrow.right"
        case .utility: return "wrench.and.screwdriver"
        }
    }
    var description: String {
        switch self {
        case .threeDChannel: return "Extract and process depth, object and auxiliary 3D channels."
        case .audio: return "Process audio dynamics, frequency and spatial sound."
        case .blurAndSharpen: return "Soften, sharpen and control image focus."
        case .borisFXMocha: return "Planar tracking and mask workflows powered by Mocha."
        case .channel: return "Process individual colour channels and alpha."
        case .cinema4D: return "Integrate Cinema 4D scene and render workflows."
        case .colorCorrection: return "Correct exposure, colour balance, hue and saturation."
        case .distort: return "Warp, displace and transform image geometry."
        case .generate: return "Generate gradients, patterns and synthetic imagery."
        case .immersiveVideo: return "Process 360-degree and immersive video."
        case .keying: return "Isolate subjects and remove keyed backgrounds."
        case .matte: return "Create, expand and refine alpha or luminance mattes."
        case .noiseAndGrain: return "Add, remove and control image noise and grain."
        case .obsolete: return "Legacy effects retained for project compatibility."
        case .perspective: return "Adjust perspective, projection and 3D-like geometry."
        case .simulation: return "Create procedural physical and particle simulations."
        case .stylize: return "Apply graphic treatments, glows and edge styling."
        case .text: return "Generate and process text and timecode."
        case .time: return "Process neighbouring frames and temporal motion."
        case .transition: return "Blend between visual states over time."
        case .utility: return "Colour management and general-purpose processing."
        }
    }
}

enum TimelineEffectCatalog {
    static var availableCategories: [TimelineEffectCategory] {
        TimelineEffectCategory.allCases.filter { category in TimelineEffectKind.allCases.contains { $0.categoryGroup == category } }
    }
    static func effects(in category: TimelineEffectCategory) -> [TimelineEffectKind] {
        TimelineEffectKind.allCases.filter { $0.categoryGroup == category }
    }
}

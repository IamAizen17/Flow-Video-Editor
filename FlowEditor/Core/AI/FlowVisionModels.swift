import Foundation

struct FlowVisionTextItem: Codable, Equatable, Identifiable {
    var id: String { "\(text)-\(Int(confidence * 10_000))" }
    let text: String
    let confidence: Double
    let boundingBox: FlowVisionRect
}

struct FlowVisionClassification: Codable, Equatable, Identifiable {
    var id: String { identifier }
    let identifier: String
    let confidence: Double
}

struct FlowVisionRect: Codable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct FlowVisionPoint: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let x: Double
    let y: Double
    let confidence: Double
}

struct FlowVisionFaceLandmark: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let points: [FlowVisionPoint]
}

struct FlowVisionFace: Codable, Equatable, Identifiable {
    let id: Int
    let boundingBox: FlowVisionRect
    let confidence: Double
    let roll: Double?
    let yaw: Double?
    let landmarks: [FlowVisionFaceLandmark]
}

struct FlowVisionContour: Codable, Equatable, Identifiable {
    let id: Int
    let points: [FlowVisionPoint]
    let childCount: Int
}

struct FlowVisionBarcode: Codable, Equatable, Identifiable {
    var id: String { "\(payload ?? "unreadable")-\(symbology)" }
    let payload: String?
    let symbology: String
    let confidence: Double
    let boundingBox: FlowVisionRect
}

struct FlowVisionShape: Codable, Equatable, Identifiable {
    let id: Int
    let boundingBox: FlowVisionRect
    let confidence: Double
    let corners: [FlowVisionPoint]
}

struct FlowVisionPoint3D: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let x: Double
    let y: Double
    let z: Double
    let confidence: Double
}

enum FlowVisionAnalysisModule: String, CaseIterable, Codable, Hashable {
    case textRecognition
    case classification
    case faces
    case humanRectangles
    case barcodes
    case rectangles
    case documents
    case bodyPose
    case bodyPose3D
    case handPose
    case animalPose
    case contours
    case horizon
    case saliency
    case aesthetics

    static var all: Set<FlowVisionAnalysisModule> { Set(allCases) }
}

struct FlowVisionAnalysisResult: Codable, Equatable {
    let createdAt: Date
    let imageWidth: Int
    let imageHeight: Int
    var text: [FlowVisionTextItem] = []
    var classifications: [FlowVisionClassification] = []
    var faces: [FlowVisionFace] = []
    var humanRectangles: [FlowVisionRect] = []
    var barcodes: [FlowVisionBarcode] = []
    var rectangles: [FlowVisionShape] = []
    var bodyPose: [[FlowVisionPoint]] = []
    var bodyPose3D: [FlowVisionPoint3D] = []
    var animalPose: [[FlowVisionPoint]] = []
    var faceCaptureQuality: [Double] = []
    var documentRectangles: [FlowVisionShape] = []
    var handPose: [[FlowVisionPoint]] = []
    var contourCount: Int = 0\n    var contours: [FlowVisionContour] = []
    var horizonAngle: Double?
    var attentionRegions: [FlowVisionRect] = []
    var objectnessRegions: [FlowVisionRect] = []
    var aestheticsScore: Double?
}

struct FlowVisionVideoFrameResult: Codable, Equatable, Identifiable {
    var id: Int { frameIndex }
    let frameIndex: Int
    let timeSeconds: Double
    let analysis: FlowVisionAnalysisResult
}

struct FlowVisionVideoReport: Codable, Equatable {
    let sourceName: String
    let durationSeconds: Double
    let samplingRate: Double
    let frames: [FlowVisionVideoFrameResult]
}

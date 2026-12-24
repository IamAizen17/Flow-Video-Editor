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

struct FlowVisionFace: Codable, Equatable, Identifiable {
    let id: Int
    let boundingBox: FlowVisionRect
    let confidence: Double
    let roll: Double?
    let yaw: Double?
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

struct FlowVisionPoint3D: Codable, Equatable, Identifiable {\n    var id: String { name }\n    let name: String\n    let x: Double\n    let y: Double\n    let z: Double\n    let confidence: Double\n}\n\nstruct FlowVisionAnalysisResult: Codable, Equatable {
    let createdAt: Date
    let imageWidth: Int
    let imageHeight: Int
    var text: [FlowVisionTextItem] = []
    var classifications: [FlowVisionClassification] = []
    var faces: [FlowVisionFace] = []
    var humanRectangles: [FlowVisionRect] = []
    var barcodes: [FlowVisionBarcode] = []
    var rectangles: [FlowVisionShape] = []
    var bodyPose: [[FlowVisionPoint]] = []\n    var bodyPose3D: [FlowVisionPoint3D] = []\n    var animalPose: [[FlowVisionPoint]] = []\n    var faceCaptureQuality: [Double] = []\n    var documentRectangles: [FlowVisionShape] = []
    var handPose: [[FlowVisionPoint]] = []
    var contourCount: Int = 0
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

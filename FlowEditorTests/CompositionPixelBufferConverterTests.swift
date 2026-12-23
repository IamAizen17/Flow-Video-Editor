import CoreGraphics
import CoreVideo
import Foundation
import XCTest
@testable import FlowEditor

final class CompositionPixelBufferConverterTests: XCTestCase {
    func testDrawPreservesAsymmetricQuadrantOrientation() throws {
        let width = 16
        let height = 16
        var rgba = Data(count: width * height * 4)

        for y in 0..<height {
            for x in 0..<width {
                let color: (UInt8, UInt8, UInt8)
                if y < height / 2 {
                    color = x < width / 2 ? (255, 0, 0) : (0, 255, 0)
                } else {
                    color = x < width / 2 ? (0, 0, 255) : (255, 255, 0)
                }
                let offset = (y * width + x) * 4
                rgba[offset] = color.0
                rgba[offset + 1] = color.1
                rgba[offset + 2] = color.2
                rgba[offset + 3] = 255
            }
        }

        let provider = try XCTUnwrap(CGDataProvider(data: rgba as CFData))
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        )
        let image = try XCTUnwrap(CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))

        var optionalBuffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            [
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ] as CFDictionary,
            &optionalBuffer
        ), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(optionalBuffer)
        try CompositionPixelBufferConverter.draw(image, into: pixelBuffer)

        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixelBuffer)).assumingMemoryBound(to: UInt8.self)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

        func sample(x: Int, y: Int) -> (red: Int, green: Int, blue: Int) {
            let offset = y * bytesPerRow + x * 4
            return (Int(bytes[offset + 2]), Int(bytes[offset + 1]), Int(bytes[offset]))
        }

        let topLeft = sample(x: 4, y: 4)
        let topRight = sample(x: 12, y: 4)
        let bottomLeft = sample(x: 4, y: 12)
        let bottomRight = sample(x: 12, y: 12)

        XCTAssertGreaterThan(topLeft.red, 220)
        XCTAssertLessThan(topLeft.green, 35)
        XCTAssertLessThan(topLeft.blue, 35)
        XCTAssertGreaterThan(topRight.green, 220)
        XCTAssertLessThan(topRight.red, 35)
        XCTAssertLessThan(topRight.blue, 35)
        XCTAssertGreaterThan(bottomLeft.blue, 220)
        XCTAssertLessThan(bottomLeft.red, 35)
        XCTAssertLessThan(bottomLeft.green, 35)
        XCTAssertGreaterThan(bottomRight.red, 220)
        XCTAssertGreaterThan(bottomRight.green, 220)
        XCTAssertLessThan(bottomRight.blue, 35)
    }
}

import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UIKit

struct MediaInformation: Equatable {
    let fileName: String
    let fileSize: Int64
    let width: Int?
    let height: Int?
    let aspectRatio: String?
    let frameRate: Double?
    let codec: String?
    let bitrate: Int?
    let mediaType: String

    var fileSizeDescription: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    static func inspect(url: URL, kind: MediaKind, displayName: String? = nil) async throws -> MediaInformation {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        let fileSize = Int64(values.fileSize ?? 0)
        var width: Int?
        var height: Int?
        var frameRate: Double?
        var codec: String?
        var bitrate: Int?

        if kind == .image, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
            height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
        } else {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.load(.tracks)
            let preferredTrack = tracks.first { $0.mediaType == .video }
                ?? tracks.first { $0.mediaType == .audio }

            if let track = preferredTrack {
                let descriptions = try await track.load(.formatDescriptions)
                codec = descriptions.first.map { Self.codecName(CMFormatDescriptionGetMediaSubType($0)) }
                bitrate = Int(try await track.load(.estimatedDataRate).rounded())
                if track.mediaType == .video {
                    let naturalSize = try await track.load(.naturalSize)
                    let transform = try await track.load(.preferredTransform)
                    let transformed = naturalSize.applying(transform)
                    width = Int(abs(transformed.width).rounded())
                    height = Int(abs(transformed.height).rounded())
                    let fps = Double(try await track.load(.nominalFrameRate))
                    frameRate = fps.isFinite && fps > 0 ? fps : nil
                }
            }
        }

        let ratio: String?
        if let width, let height, width > 0, height > 0 {
            let divisor = Self.gcd(width, height)
            ratio = "\(width / divisor):\(height / divisor)"
        } else {
            ratio = nil
        }

        return MediaInformation(
            fileName: displayName ?? url.lastPathComponent,
            fileSize: fileSize,
            width: width,
            height: height,
            aspectRatio: ratio,
            frameRate: frameRate,
            codec: codec,
            bitrate: bitrate.flatMap { $0 > 0 ? $0 : nil },
            mediaType: kind.rawValue.capitalized
        )
    }

    private static func codecName(_ subtype: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((subtype >> 24) & 0xff),
            UInt8((subtype >> 16) & 0xff),
            UInt8((subtype >> 8) & 0xff),
            UInt8(subtype & 0xff)
        ]
        let printable = bytes.allSatisfy { (32...126).contains($0) }
        return printable ? String(bytes: bytes, encoding: .ascii) ?? String(format: "0x%08X", subtype) : String(format: "0x%08X", subtype)
    }

    private static func gcd(_ lhs: Int, _ rhs: Int) -> Int {
        var a = lhs
        var b = rhs
        while b != 0 {
            let remainder = a % b
            a = b
            b = remainder
        }
        return max(a, 1)
    }
}

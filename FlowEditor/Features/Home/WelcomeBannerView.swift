import SwiftUI
import ImageIO
import UIKit

/// Loads the optional looping welcome animation from FlowEditor/Resources/WelcomeBanner/WelcomeBanner.gif.
/// The GIF is intentionally kept outside the asset catalogue so it can be replaced without
/// changing Swift source. Frames are downsampled before being retained in memory.
struct WelcomeBannerView: View {
    @State private var animation: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [FlowTheme.accent.opacity(0.30), FlowTheme.elevated, FlowTheme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let animation {
                Image(uiImage: animation)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "waveform.path")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(FlowTheme.accent.opacity(0.8))
            }
        }
        .frame(width: 112, height: 56)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
        .accessibilityLabel("Flow Editor animated welcome artwork")
        .task {
            guard animation == nil else { return }
            animation = await Task.detached(priority: .utility) {
                Self.loadAnimation()
            }.value
        }
    }

    private static func loadAnimation() -> UIImage? {
        guard let url = Bundle.main.url(forResource: "WelcomeBanner", withExtension: "gif", subdirectory: "WelcomeBanner"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        let frameCount = min(CGImageSourceGetCount(source), 60)
        guard frameCount > 1 else { return nil }

        var frames: [UIImage] = []
        var duration: TimeInterval = 0

        for index in 0..<frameCount {
            guard let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                index,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary
            ) else { continue }

            frames.append(UIImage(cgImage: image))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let unclamped = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber
            let clamped = gif?[kCGImagePropertyGIFDelayTime] as? NSNumber
            duration += max(0.04, unclamped?.doubleValue ?? clamped?.doubleValue ?? 0.1)
        }

        guard frames.count > 1 else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(duration, 0.1))
    }
}

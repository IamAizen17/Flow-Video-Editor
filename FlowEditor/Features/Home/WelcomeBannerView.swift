import SwiftUI
import UIKit

/// Loads the optional static welcome artwork from FlowEditor/Resources/WelcomeBanner/WelcomeBanner.png.
struct WelcomeBannerView: View {
    @State private var bannerImage: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [FlowTheme.accent.opacity(0.30), FlowTheme.elevated, FlowTheme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let bannerImage {
                Image(uiImage: bannerImage)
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
        .accessibilityLabel("Flow Editor welcome artwork")
        .task {
            guard bannerImage == nil else { return }
            if let image = UIImage(named: "WelcomeBanner") {
                bannerImage = image
                return
            }
            bannerImage = await Task.detached(priority: .utility) {
                let url = Bundle.main.url(forResource: "WelcomeBanner", withExtension: "png")
                    ?? Bundle.main.url(forResource: "WelcomeBanner", withExtension: "png", subdirectory: "WelcomeBanner")
                guard let url else { return nil }
                return UIImage(contentsOfFile: url.path)
            }.value
        }
    }
}

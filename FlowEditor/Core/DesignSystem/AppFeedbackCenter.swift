import AVFoundation
import SwiftUI
import UIKit

struct AppFeedbackToast: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case error
    }

    let id: UUID
    let kind: Kind
    let title: String
    let message: String
}

@MainActor
final class AppFeedbackCenter: ObservableObject {
    static let shared = AppFeedbackCenter()
    static let preferenceKey = "flow.feedback.enabled"

    @Published private(set) var toast: AppFeedbackToast?
    private var dismissalTask: Task<Void, Never>?
    private var soundPlayer: AVAudioPlayer?

    private init() {}

    private enum FeedbackSound {
        case standard
        case achievement
    }

    func presentSuccess(_ title: String, _ message: String) {
        present(kind: .success, title: title, message: message)
    }

    func presentAchievement(_ title: String, _ message: String) {
        present(kind: .success, title: title, message: message, sound: .achievement)
    }

    func presentError(_ title: String, _ message: String) {
        present(kind: .error, title: title, message: message)
    }

    func dismiss() {
        dismissalTask?.cancel()
        dismissalTask = nil
        if UserDefaults.standard.bool(forKey: "flow.customization.reduceMotion") {
            toast = nil
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                toast = nil
            }
        }
    }

    private func present(kind: AppFeedbackToast.Kind, title: String, message: String, sound: FeedbackSound = .standard) {
        let item = AppFeedbackToast(id: UUID(), kind: kind, title: title, message: message)
        dismissalTask?.cancel()
        if UserDefaults.standard.bool(forKey: "flow.customization.reduceMotion") {
            toast = item
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                toast = item
            }
        }

        if UserDefaults.standard.object(forKey: Self.preferenceKey) as? Bool ?? true {
            playFeedback(for: kind, sound: sound)
        }

        dismissalTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self, self.toast?.id == item.id else { return }
            self.dismiss()
        }
    }

    private func playFeedback(for kind: AppFeedbackToast.Kind, sound: FeedbackSound) {
        if UserDefaults.standard.object(forKey: "flow.customization.haptics") as? Bool ?? true {
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(kind == .success ? .success : .error)
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true)
            let audioData = sound == .achievement ? Self.makeAwwTone() : Self.makeTone(isError: kind == .error)
            soundPlayer = try AVAudioPlayer(data: audioData)
            soundPlayer?.volume = 0.65
            soundPlayer?.prepareToPlay()
            soundPlayer?.play()
        } catch {
            // Feedback must never interrupt the task that just completed.
        }
    }

    private static func makeAwwTone() -> Data {
        let sampleRate: UInt32 = 44_100
        let duration = 0.62
        let sampleCount = Int(Double(sampleRate) * duration)
        let dataSize = UInt32(sampleCount * MemoryLayout<Int16>.size)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLE(dataSize + 36)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.appendLE(UInt32(16))
        data.appendLE(UInt16(1))
        data.appendLE(UInt16(1))
        data.appendLE(sampleRate)
        data.appendLE(sampleRate * 2)
        data.appendLE(UInt16(2))
        data.appendLE(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.appendLE(dataSize)

        for index in 0..<sampleCount {
            let time = Double(index) / Double(sampleRate)
            let pitch = 430 - 135 * min(time / duration, 1)
            let envelope = min(time / 0.035, 1) * min((duration - time) / 0.12, 1)
            let voice = sin(2 * Double.pi * pitch * time) * 0.15
                + sin(2 * Double.pi * pitch * 2 * time) * 0.055
                + sin(2 * Double.pi * pitch * 3 * time) * 0.018
            let vowel = sin(2 * Double.pi * 820 * time) * 0.035
                + sin(2 * Double.pi * 1_180 * time) * 0.018
                + sin(2 * Double.pi * 2_350 * time) * 0.006
            let sample = (voice + vowel) * envelope
            let pcm = Int16((sample * Double(Int16.max)).rounded())
            data.appendLE(UInt16(bitPattern: pcm))
        }
        return data
    }

    private static func makeTone(isError: Bool) -> Data {
        let sampleRate: UInt32 = 44_100
        let sampleCount = Int(Double(sampleRate) * 0.24)
        let dataSize = UInt32(sampleCount * MemoryLayout<Int16>.size)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLE(dataSize + 36)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.appendLE(UInt32(16))
        data.appendLE(UInt16(1))
        data.appendLE(UInt16(1))
        data.appendLE(sampleRate)
        data.appendLE(sampleRate * 2)
        data.appendLE(UInt16(2))
        data.appendLE(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.appendLE(dataSize)

        for index in 0..<sampleCount {
            let time = Double(index) / Double(sampleRate)
            let frequency: Double
            if isError {
                frequency = time < 0.12 ? 330 : 247
            } else {
                frequency = time < 0.10 ? 1_046.5 : 1_318.5
            }
            let envelope = min(time / 0.012, 1) * max(1 - time / 0.24, 0)
            let sample = sin(2 * Double.pi * frequency * time) * envelope * 0.22
            let pcm = Int16((sample * Double(Int16.max)).rounded())
            data.appendLE(UInt16(bitPattern: pcm))
        }
        return data
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}

struct AppToastOverlay: View {
    @ObservedObject private var center = AppFeedbackCenter.shared

    var body: some View {
        Group {
            if let toast = center.toast {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: toast.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(toast.kind == .success ? FlowTheme.accent : Color.orange)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(toast.title)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text(toast.message)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button { center.dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss notification")
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .frame(maxWidth: 360, alignment: .leading)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(FlowTheme.separator, lineWidth: 1))
                .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                .contentShape(RoundedRectangle(cornerRadius: 13))
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    if abs(value.translation.width) > 36 { center.dismiss() }
                })
                .allowsHitTesting(true)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

import SwiftUI

struct FlowSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var valueLabel: String? = nil
    @GestureState private var isDragging = false

    private var progress: CGFloat {
        guard range.upperBound > range.lowerBound else { return 0 }
        return CGFloat(1 - (value - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped(to: 0...1)
    }

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(FlowTheme.elevated).frame(height: 7)
                    Capsule().fill(LinearGradient(colors: [FlowTheme.accent.opacity(0.55), FlowTheme.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(7, width * progress), height: 7)
                    Circle()
                        .fill(FlowTheme.primaryText)
                        .frame(width: isDragging ? 24 : 20, height: isDragging ? 24 : 20)
                        .overlay(Circle().stroke(FlowTheme.accent, lineWidth: 3))
                        .shadow(color: FlowTheme.accent.opacity(0.28), radius: 5)
                        .offset(x: min(max(width * progress - 10, 0), width - 20))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { gesture in
                        let fraction = 1 - min(max(gesture.location.x / width, 0), 1)
                        let raw = range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound)
                        let snapped = (raw / max(step, 0.0001)).rounded() * max(step, 0.0001)
                        value = min(max(snapped, range.lowerBound), range.upperBound)
                    })
            }
            .frame(height: 26)
            HStack {
                Text(range.upperBound.formatted(.number.precision(.fractionLength(0...1))))
                Spacer()
                Text(valueLabel ?? value.formatted(.number.precision(.fractionLength(0...1))))
                    .foregroundStyle(FlowTheme.accent)
                Spacer()
                Text(range.lowerBound.formatted(.number.precision(.fractionLength(0...1))))
            }
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .foregroundStyle(FlowTheme.secondaryText)
        }
        .accessibilityElement()
        .accessibilityLabel("Value")
        .accessibilityValue(value.formatted())
        .accessibilityAdjustableAction { direction in
            let adjustment = direction == .increment ? step : -step
            value = min(max(value + adjustment, range.lowerBound), range.upperBound)
        }
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}

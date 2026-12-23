import SwiftUI

struct FlowRulerSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var suffix: String = ""
    var tickCount: Int = 21
    var onEditingChanged: ((Bool) -> Void)? = nil

    @State private var dragStartValue = 0.0
    @State private var dragTranslation: CGFloat = 0
    @State private var isDragging = false

    private var rangeSpan: Double {
        max(range.upperBound - range.lowerBound, 0.0001)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Text("\(formattedValue)\(suffix)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
            }

            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                ZStack {
                    Canvas { context, size in
                        let spacing = max(size.width / CGFloat(max(tickCount, 2)), 5)
                        let phase = dragTranslation.truncatingRemainder(dividingBy: spacing)
                        let center = size.width / 2
                        for index in -48...48 {
                            let x = center + CGFloat(index) * spacing - phase
                            guard x >= -1 && x <= size.width + 1 else { continue }
                            let major = index.isMultiple(of: 5)
                            let tickHeight: CGFloat = major ? 17 : 9
                            var tick = Path()
                            tick.move(to: CGPoint(x: x, y: size.height - tickHeight))
                            tick.addLine(to: CGPoint(x: x, y: size.height))
                            context.stroke(tick, with: .color(major ? FlowTheme.secondaryText : FlowTheme.separator), lineWidth: 1)
                        }
                    }
                    Rectangle()
                        .fill(FlowTheme.accent)
                        .frame(width: 2, height: 29)
                        .shadow(color: FlowTheme.accent.opacity(0.3), radius: 4)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                dragStartValue = value
                                onEditingChanged?(true)
                            }
                            dragTranslation = -gesture.translation.width
                            let raw = dragStartValue - Double(gesture.translation.width / width) * rangeSpan * 0.65
                            let safeStep = max(step, 0.0001)
                            let snapped = (raw / safeStep).rounded() * safeStep
                            value = min(max(snapped, range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in
                            isDragging = false
                            dragTranslation = 0
                            onEditingChanged?(false)
                        }
                )
            }
            .frame(height: 30)

            HStack {
                Text("\(range.upperBound.formatted())\(suffix)")
                Spacer()
                Text("\(range.lowerBound.formatted())\(suffix)")
            }
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(FlowTheme.subtleText)
        }
        .padding(.vertical, 2)
    }

    private var formattedValue: String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.2f", value)
    }
}

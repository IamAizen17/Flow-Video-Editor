import SwiftUI

struct TimelineClipSpeedPanel: View {
    let initialRate: Double
    let onChange: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rate: Double

    init(initialRate: Double, onChange: @escaping (Double) -> Void) {
        self.initialRate = initialRate
        self.onChange = onChange
        _rate = State(initialValue: min(max(initialRate, 0.25), 4))
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("PLAYBACK RATE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(FlowTheme.secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(rate.formatted(.number.precision(.fractionLength(2))))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("×")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(FlowTheme.accent)
                    }
                }

                FlowRulerSlider(title: "Speed", value: $rate, range: 0.25...4, step: 0.05, suffix: "×", tickCount: 31)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach([0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0], id: \.self) { preset in
                        Button {
                            rate = preset
                        } label: {
                            Text("\(preset.formatted(.number.precision(.fractionLength(0...2))))×")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(abs(rate - preset) < 0.001 ? FlowTheme.background : FlowTheme.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(abs(rate - preset) < 0.001 ? FlowTheme.accent : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                    }
                }

                Text("Changing speed adjusts the clip's duration while preserving its source in-point and trimmed source range. Audio pitch preservation is not available yet.")
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(18)
            .background(FlowTheme.background)
            .navigationTitle("Clip Speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onChange(rate)
                        dismiss()
                    }
                    .disabled(abs(rate - initialRate) < 0.001)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

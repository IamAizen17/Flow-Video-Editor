import SwiftUI

struct FlowSectionLabel: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(title.uppercased())
                .font(FlowTypography.technical)
                .tracking(1.0)
                .foregroundStyle(FlowTheme.secondaryText)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing.uppercased())
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(FlowTheme.subtleText)
            }
        }
    }
}

struct FlowUnavailableFeatureRow: View {
    let title: String
    let detail: String
    var symbol: String = "lock"
    var statusLabel: String = "NO ENGINE"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(FlowTheme.subtleText)
                .frame(width: 32, height: 32)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(FlowTypography.control)
                        .foregroundStyle(FlowTheme.secondaryText)
                    Text(statusLabel)
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(FlowTheme.subtleText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(FlowTheme.elevated, in: Capsule())
                }
                Text(detail)
                    .font(FlowTypography.metadata)
                    .foregroundStyle(FlowTheme.subtleText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: FlowCornerRadius.control))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.7))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(statusLabel.lowercased()). \(detail)")
    }
}

struct FlowCompactIconButton: View {
    let symbol: String
    let accessibilityLabel: String
    var isEmphasized = false
    var isSelected = false
    var isDestructive = false
    var isDisabled = false
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: isEmphasized ? .bold : .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(background)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(border, lineWidth: isEmphasized || isSelected ? 1 : 0.7)
                }
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .disabled(isDisabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foreground: Color {
        if isDisabled { return FlowTheme.subtleText }
        if isDestructive { return Color.red }
        return isEmphasized ? Color.white : (isSelected ? FlowTheme.accent : FlowTheme.primaryText)
    }

    private var background: Color {
        if isEmphasized { return FlowTheme.accent }
        if isSelected { return FlowTheme.accent.opacity(0.16) }
        return FlowTheme.elevated.opacity(0.88)
    }

    private var border: Color {
        if isEmphasized || isSelected { return FlowTheme.accent.opacity(0.75) }
        return FlowTheme.separator
    }
}

struct FlowEditorControlButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

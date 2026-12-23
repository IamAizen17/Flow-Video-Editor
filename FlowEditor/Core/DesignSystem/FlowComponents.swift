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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isEmphasized ? FlowTheme.background : FlowTheme.primaryText)
                .frame(width: 40, height: 40)
                .background(isEmphasized ? FlowTheme.accent : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

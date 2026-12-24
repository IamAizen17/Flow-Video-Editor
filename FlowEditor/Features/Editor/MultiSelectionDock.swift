import SwiftUI

struct MultiSelectionDock: View {
    let selectedCount: Int
    let onSelectAll: () -> Void
    let onClear: () -> Void
    let onDone: () -> Void
    let onPullTogether: () -> Void
    let onPullPreservingSpacing: () -> Void
    let onAlignLeft: () -> Void
    let onAlignCenter: () -> Void
    let onAlignRight: () -> Void
    let onPrecompose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("Selected \(selectedCount)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Button("Select All", action: onSelectAll)
                Button("Clear", action: onClear)
                Button("Done", action: onDone).foregroundStyle(FlowTheme.accent)
            }
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(FlowTheme.separator, lineWidth: 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    actionButton("arrow.down.to.line", "Pull together", action: onPullTogether)
                    actionButton("arrow.down.to.line.fill", "Pull with spacing", action: onPullPreservingSpacing)
                    actionButton("square.stack.3d.up", "Precompose", action: onPrecompose)
                    Rectangle().fill(FlowTheme.separator).frame(width: 1, height: 28)
                    alignmentButton("align.horizontal.left", "Align left", action: onAlignLeft)
                    alignmentButton("align.horizontal.center", "Align center", action: onAlignCenter)
                    alignmentButton("align.horizontal.right", "Align right", action: onAlignRight)
                }
                .padding(.horizontal, 10)
            }
            .frame(height: 52)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(FlowTheme.separator, lineWidth: 1))
        }
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }

    private func actionButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 8, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(FlowTheme.primaryText)
            .padding(.horizontal, 9)
            .frame(height: 34)
            .background(FlowTheme.elevated.opacity(0.8), in: Capsule())
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .accessibilityLabel(title)
    }

    private func alignmentButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
                .frame(width: 31, height: 34)
                .background(FlowTheme.elevated.opacity(0.8), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .accessibilityLabel(title)
    }
}

import SwiftUI

struct TimelineTrackListView<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                content
            }
            .padding(.bottom, 18)
        }
        .accessibilityIdentifier("editor.timeline.tracks")
    }
}

struct TimelineLayerHierarchyLabel: View {
    let index: Int
    let iconName: String
    let title: String
    let selected: Bool
    let tint: Color
    let isLocked: Bool
    let isPrimary: Bool
    let depth: Int
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 3) {
            Text(String(format: "%02d", index + 1))
                .font(.system(size: 7, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? FlowTheme.background : FlowTheme.secondaryText)
                .frame(width: 13, height: 14)
                .background(selected ? tint : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 3))
            Image(systemName: iconName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(selected ? tint : FlowTheme.secondaryText)
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(selected ? FlowTheme.primaryText : FlowTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(FlowTheme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 4 + CGFloat(max(depth, 0)) * 6)
        .padding(.trailing, 4)
        .frame(width: width, height: height)
        .background(isPrimary ? FlowTheme.elevated : (selected ? FlowTheme.elevated.opacity(0.92) : FlowTheme.surface))
        .overlay(alignment: .trailing) {
            if selected {
                Rectangle().fill(tint.opacity(0.72)).frame(width: 1)
            }
        }
        .overlay(alignment: .leading) {
            if isPrimary {
                Rectangle().fill(FlowTheme.accent).frame(width: 2)
            }
        }
    }
}

struct TimelineLayerHierarchyDisclosure: View {
    let hasChildren: Bool
    let isCollapsed: Bool
    let width: CGFloat
    let height: CGFloat
    let onToggle: () -> Void

    var body: some View {
        if hasChildren {
            Button(action: onToggle) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .frame(width: width, height: height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel(isCollapsed ? "Expand child layers" : "Collapse child layers")
        } else {
            Color.clear
                .frame(width: width, height: height)
                .accessibilityHidden(true)
        }
    }
}

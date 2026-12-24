import SwiftUI

struct ShapePickerPanel: View {
    private struct ShapeOption: Identifiable {
        let title: String
        let shape: TimelineShapeKind?
        let symbol: String
        var id: String { title }
    }

    let onSelect: (TimelineShapeKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPage = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    private let pages: [[ShapeOption]] = [
        [
            ShapeOption(title: "Circle", shape: .ellipse, symbol: "circle.fill"),
            ShapeOption(title: "Square", shape: .rectangle, symbol: "square.fill"),
            ShapeOption(title: "Rounded", shape: .roundedRectangle, symbol: "square.rounded.fill"),
            ShapeOption(title: "Capsule", shape: nil, symbol: "capsule.fill"),
            ShapeOption(title: "Triangle", shape: .triangle, symbol: "triangle.fill"),
            ShapeOption(title: "Right Triangle", shape: .rightTriangle, symbol: "triangle.lefthalf.filled"),
            ShapeOption(title: "Polygon", shape: .polygon, symbol: "hexagon.fill"),
            ShapeOption(title: "Star", shape: .star, symbol: "star.fill"),
            ShapeOption(title: "Cross", shape: .cross, symbol: "plus"),
            ShapeOption(title: "Ring", shape: .ring, symbol: "circle"),
            ShapeOption(title: "Slice", shape: nil, symbol: "circle.lefthalf.filled"),
            ShapeOption(title: "Flower", shape: nil, symbol: "flower"),
            ShapeOption(title: "Arrow", shape: .arrow, symbol: "arrow.right"),
            ShapeOption(title: "Pentagon", shape: .pentagon, symbol: "pentagon.fill"),
            ShapeOption(title: "Octagon", shape: .octagon, symbol: "octagon.fill"),
            ShapeOption(title: "Trapezoid", shape: .trapezoid, symbol: "trapezoid.fill"),
            ShapeOption(title: "Parallelogram", shape: .parallelogram, symbol: "parallelogram"),
            ShapeOption(title: "Star 4", shape: nil, symbol: "staroflife.fill"),
            ShapeOption(title: "Star 6", shape: nil, symbol: "star.circle.fill"),
            ShapeOption(title: "Gear", shape: nil, symbol: "gearshape.fill")
        ],
        [
            ShapeOption(title: "Diamond", shape: .diamond, symbol: "diamond.fill"),
            ShapeOption(title: "Hexagon", shape: .hexagon, symbol: "hexagon.fill"),
            ShapeOption(title: "Chevron", shape: .chevron, symbol: "chevron.right"),
            ShapeOption(title: "Plus", shape: .plus, symbol: "plus"),
            ShapeOption(title: "Line", shape: .line, symbol: "line.diagonal"),
            ShapeOption(title: "Speech Bubble", shape: .speechBubble, symbol: "bubble.left.fill"),
            ShapeOption(title: "Starburst", shape: .starburst, symbol: "sun.max.fill"),
            ShapeOption(title: "Path", shape: .path, symbol: "point.topleft.down.to.point.bottomright.curvepath"),
            ShapeOption(title: "Heart", shape: .heart, symbol: "heart.fill")
        ]
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "square.on.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                Text("Shape")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FlowEditorControlButtonStyle())
                .accessibilityLabel("Close shape picker")
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                Rectangle().fill(FlowTheme.separator).frame(height: 0.8)
            }

            TabView(selection: $selectedPage) {
                ForEach(pages.indices, id: \.self) { page in
                    LazyVGrid(columns: columns, spacing: 7) {
                        ForEach(pages[page]) { option in
                            shapeButton(for: option)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                    .frame(maxWidth: 720, maxHeight: .infinity, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 344)

            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { page in
                    Circle()
                        .fill(selectedPage == page ? FlowTheme.accent : FlowTheme.secondaryText.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.top, 3)
            .padding(.bottom, 10)
        }
        .background(FlowTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.shapePicker")
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func shapeButton(for option: ShapeOption) -> some View {
        if let kind = option.shape {
            Button {
                onSelect(kind)
                dismiss()
            } label: {
                VStack(spacing: 6) {
                    TimelineShapePreview(
                        shape: TimelineShape(kind: kind, width: 80, height: 80)
                    )
                    .frame(width: 29, height: 29)
                    .frame(maxWidth: .infinity)
                    Text(option.title)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(FlowTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 72)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.7))
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("Add \(option.title) shape layer")
        } else {
            VStack(spacing: 5) {
                Image(systemName: option.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(FlowTheme.subtleText)
                    .frame(height: 29)
                Text(option.title)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .lineLimit(1)
                Text("NO ENGINE")
                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .background(FlowTheme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 0.7, dash: [3, 3])))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(option.title), unavailable because no shape engine is implemented")
        }
    }
}

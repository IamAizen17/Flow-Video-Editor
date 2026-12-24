import SwiftUI

struct VectorDrawingPanel: View {
    let onFinish: ([[Double]]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var points: [CGPoint] = []

    var body: some View {
        NavigationView {
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("VECTOR PATH")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(FlowTheme.accent)
                        Text("Tap or drag in the canvas to place path points.")
                            .font(.system(size: 11))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                    Text("\(points.count) POINTS")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText)
                }

                GeometryReader { geometry in
                    Canvas { context, size in
                        let locations = points.map {
                            CGPoint(x: $0.x * size.width, y: $0.y * size.height)
                        }
                        if locations.count > 1 {
                            var path = Path()
                            path.move(to: locations[0])
                            for point in locations.dropFirst() {
                                path.addLine(to: point)
                            }
                            context.stroke(
                                path,
                                with: .color(FlowTheme.accent),
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                            )
                        }
                        for (index, point) in locations.enumerated() {
                            let rect = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
                            context.fill(Path(ellipseIn: rect), with: .color(FlowTheme.accent))
                            context.stroke(Path(ellipseIn: rect), with: .color(FlowTheme.background), lineWidth: 1.5)
                            if index == 0 {
                                let start = CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)
                                context.stroke(Path(ellipseIn: start), with: .color(.white.opacity(0.85)), lineWidth: 1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(FlowTheme.separator, lineWidth: 1))
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { gesture in
                                let point = CGPoint(
                                    x: min(max(gesture.location.x / max(geometry.size.width, 1), 0), 1),
                                    y: min(max(gesture.location.y / max(geometry.size.height, 1), 0), 1)
                                )
                                points.append(point)
                            }
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        _ = points.popLast()
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(points.isEmpty)
                    .buttonStyle(.bordered)
                    Button {
                        points.removeAll()
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .disabled(points.isEmpty)
                    .buttonStyle(.bordered)
                    Spacer()
                    Text("MIN. 2 POINTS")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(FlowTheme.subtleText)
                }
            }
            .padding(16)
            .background(FlowTheme.background)
            .navigationTitle("Draw Vector Path")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    FlowActionButton(
                        title: "Add Path",
                        symbol: "plus",
                        appearance: .primary,
                        height: 34,
                        isDisabled: points.count < 2
                    ) {
                        onFinish(points.map { [Double($0.x), Double($0.y)] })
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

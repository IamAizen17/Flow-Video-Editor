import SwiftUI

private struct FlowOnboardingTheme: Identifiable {
    let name: String
    let detail: String
    let symbol: String
    var id: String { name }
}

struct FlowOnboardingView: View {
    let onComplete: (String) -> Void
    @AppStorage("flow.customization.reduceMotion") private var reduceMotion = false
    @State private var page = 0
    @State private var selectedTheme = "Flow Default"
    @State private var artworkIsActive = false
    @State private var didFinish = false

    private let themes = [
        FlowOnboardingTheme(name: "Flow Default", detail: "Flow's signature dark interface", symbol: "moon.stars.fill"),
        FlowOnboardingTheme(name: "White Theme", detail: "A bright, high-contrast workspace", symbol: "sun.max.fill"),
        FlowOnboardingTheme(name: "Dark Theme (OLED)", detail: "True black surfaces for OLED displays", symbol: "circle.lefthalf.filled")
    ]

    var body: some View {
        ZStack {
            FlowTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image("FlowIcon").resizable().scaledToFit().frame(width: 27, height: 27)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    Text("FLOW").font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(2.2).foregroundStyle(FlowTheme.primaryText)
                    Spacer()
                    Text("INTRODUCTION").font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.1).foregroundStyle(FlowTheme.subtleText)
                }
                .padding(.horizontal, 22).padding(.top, 18)

                TabView(selection: $page) {
                    welcomePage.tag(0)
                    workflowPage.tag(1)
                    themePage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: page)

                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule().fill(index == page ? FlowTheme.accent : FlowTheme.separator)
                            .frame(width: index == page ? 23 : 7, height: 6)
                    }
                    Spacer()
                    if page > 0 {
                        Button { move(to: page - 1) } label: {
                            Image(systemName: "arrow.left").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText).frame(width: 42, height: 42)
                                .background(FlowTheme.surface, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: advance) {
                        HStack(spacing: 8) {
                            Text(page == 2 ? "Start Creating" : "Continue")
                                .font(.system(size: 11, weight: .bold))
                            Image(systemName: page == 2 ? "checkmark" : "arrow.right")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.white).padding(.horizontal, 17).frame(height: 42)
                        .background(FlowTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 18)
            }
        }
        .preferredColorScheme(selectedTheme == "White Theme" ? .light : .dark)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                artworkIsActive = true
            }
        }
        .task {
            while !didFinish && page < 2 {
                try? await Task.sleep(nanoseconds: 5_500_000_000)
                guard !Task.isCancelled, !didFinish else { return }
                if page < 2 { move(to: page + 1) }
            }
        }
    }

    private var welcomePage: some View {
        VStack(spacing: 25) {
            Spacer(minLength: 8)
            ZStack {
                Circle().stroke(FlowTheme.accent.opacity(0.13), lineWidth: 1)
                    .frame(width: 230, height: 230).scaleEffect(artworkIsActive ? 1.08 : 0.94)
                Circle().stroke(FlowTheme.accent.opacity(0.28), lineWidth: 1)
                    .frame(width: 176, height: 176).scaleEffect(artworkIsActive ? 0.92 : 1.08)
                RoundedRectangle(cornerRadius: 28).fill(FlowTheme.surface).frame(width: 112, height: 112)
                    .overlay { Image("FlowIcon").resizable().scaledToFit().padding(15) }
                    .rotationEffect(.degrees(artworkIsActive ? 5 : -5))
                    .shadow(color: FlowTheme.accent.opacity(0.22), radius: 28)
                Image(systemName: "sparkle").font(.system(size: 23, weight: .medium))
                    .foregroundStyle(FlowTheme.accent).offset(x: 91, y: -78)
                Image(systemName: "waveform").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent.opacity(0.8)).offset(x: -100, y: 65)
            }
            .frame(height: 245)
            VStack(spacing: 9) {
                Text("WELCOME TO FLOW")
                    .font(.system(size: 23, weight: .heavy, design: .rounded))
                    .foregroundStyle(FlowTheme.primaryText)
                Text("Your ideas. Your timeline. Your motion.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Text("A creative workspace built to make every frame count.")
                    .font(.system(size: 10)).foregroundStyle(FlowTheme.subtleText)
                    .multilineTextAlignment(.center).frame(maxWidth: 270)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 24)
    }

    private var workflowPage: some View {
        VStack(spacing: 23) {
            Spacer()
            VStack(alignment: .leading, spacing: 7) {
                Text("YOUR CREATIVE WORKFLOW")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.3).foregroundStyle(FlowTheme.accent)
                Text("From first frame to final cut.")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(FlowTheme.primaryText)
                Text("Everything you need to shape a composition, animate details and bring the edit together.")
                    .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
            }
            VStack(spacing: 10) {
                workflowStep("01", "Create", "Choose your canvas and composition settings.", "rectangle.on.rectangle")
                workflowStep("02", "Build", "Import media, arrange layers and refine your timeline.", "square.stack.3d.up")
                workflowStep("03", "Animate", "Add keyframes and adjust motion with precision.", "waveform.path")
                workflowStep("04", "Export", "Render your finished work and share it.", "square.and.arrow.up")
            }
            Spacer()
        }
        .padding(.horizontal, 22)
    }

    private var themePage: some View {
        VStack(alignment: .leading, spacing: 15) {
            Spacer()
            VStack(alignment: .leading, spacing: 7) {
                Text("MAKE IT YOURS")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.3).foregroundStyle(FlowTheme.accent)
                Text("Choose your look.")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(FlowTheme.primaryText)
                Text("You can change this later in Settings.")
                    .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
            }
            ForEach(themes) { theme in
                Button { selectedTheme = theme.name } label: {
                    HStack(spacing: 12) {
                        Image(systemName: theme.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(FlowTheme.accent).frame(width: 40, height: 40)
                            .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(theme.name).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text(theme.detail).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                        }
                        Spacer()
                        if selectedTheme == theme.name {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 17)).foregroundStyle(FlowTheme.accent)
                        }
                    }
                    .padding(12)
                    .background(selectedTheme == theme.name ? FlowTheme.accent.opacity(0.09) : FlowTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(selectedTheme == theme.name ? FlowTheme.accent : FlowTheme.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 22)
    }

    private func workflowStep(_ number: String, _ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(spacing: 11) {
            Text(number).font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(FlowTheme.accent).frame(width: 29, height: 29)
                .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                Text(detail).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle(FlowTheme.subtleText)
        }
        .padding(11).background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func move(to nextPage: Int) {
        let bounded = min(max(nextPage, 0), 2)
        if reduceMotion { page = bounded }
        else { withAnimation(.easeInOut(duration: 0.35)) { page = bounded } }
    }

    private func advance() {
        guard page == 2 else { move(to: page + 1); return }
        didFinish = true
        onComplete(selectedTheme)
    }
}

import SwiftUI

enum FlowTheme {
    private static var theme: String {
        UserDefaults.standard.string(forKey: "flow.theme") ?? "Flow Default"
    }

    private static func storedColor(_ key: String, fallback: String) -> Color {
        Color(hex: UserDefaults.standard.string(forKey: key) ?? fallback)
    }

    static var background: Color {
        switch theme {
        case "White Theme": return Color(hex: "#F3F5F8")
        case "Dark Theme (OLED)": return .black
        case "Eye Protection": return Color(hex: "#DCE6D2")
        case "Custom": return storedColor("flow.theme.background", fallback: "#080D16")
        default: return Color(hex: "#080D16")
        }
    }

    static var surface: Color {
        switch theme {
        case "White Theme": return Color(hex: "#FFFFFF")
        case "Dark Theme (OLED)": return Color(hex: "#09000F")
        case "Eye Protection": return Color(hex: "#E8EEDF")
        case "Custom": return storedColor("flow.theme.surface", fallback: "#111A27")
        default: return Color(hex: "#111A27")
        }
    }

    static var elevated: Color {
        switch theme {
        case "White Theme": return Color(hex: "#E8EDF3")
        case "Dark Theme (OLED)": return Color(hex: "#130D20")
        case "Eye Protection": return Color(hex: "#D0DAC5")
        case "Custom": return storedColor("flow.theme.elevated", fallback: "#1A2738")
        default: return Color(hex: "#1A2738")
        }
    }

    static var raised: Color {
        theme == "White Theme" ? Color(hex: "#DDE5EE") : Color(hex: "#23344A")
    }

    static var accent: Color {
        let selected = UserDefaults.standard.string(forKey: "flow.customization.accent") ?? "#3185FF"
        if theme == "Custom" {
            return storedColor("flow.theme.accent", fallback: selected)
        }
        if theme == "White Theme" || theme == "Eye Protection" {
            return Color(hex: selected == "#3185FF" ? "#1D5FC7" : selected)
        }
        return Color(hex: selected)
    }

    static func interfaceFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let scale = UserDefaults.standard.object(forKey: "flow.customization.fontScale") as? Double ?? 1.0
        let family = UserDefaults.standard.string(forKey: "flow.customization.fontFamily") ?? "System"
        let scaledSize = size * CGFloat(min(max(scale, 0.85), 1.25))
        if family == "System" || family.isEmpty {
            return .system(size: scaledSize, weight: weight)
        }
        return .custom(family, size: scaledSize).weight(weight)
    }

    private static var lightSurface: Bool {
        if theme == "White Theme" || theme == "Eye Protection" { return true }
        guard theme == "Custom" else { return false }
        let hex = UserDefaults.standard.string(forKey: "flow.theme.background") ?? "#080D16"
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x090B0F
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.58
    }

    static var primaryText: Color {
        lightSurface ? Color(hex: "#17202B") : Color(hex: "#F3F6FA")
    }

    static var secondaryText: Color {
        lightSurface ? Color(hex: "#526070") : Color(hex: "#929CAB")
    }

    static var subtleText: Color {
        lightSurface ? Color(hex: "#75808C") : Color(hex: "#667181")
    }

    static var separator: Color {
        ["White Theme", "Eye Protection"].contains(theme)
            ? Color.black.opacity(0.10)
            : Color(hex: "#2A3B50").opacity(0.9)
    }

    static func panel<Content: ShapeStyle>(_ style: Content) -> some View {
        Rectangle().fill(style)
    }
}


enum FlowSpacing {
    private static var scale: CGFloat {
        UserDefaults.standard.string(forKey: "flow.customization.density") == "Compact" ? 0.85 : 1.0
    }
    static var xxs: CGFloat { 4 * scale }
    static var xs: CGFloat { 6 * scale }
    static var small: CGFloat { 8 * scale }
    static var medium: CGFloat { 12 * scale }
    static var large: CGFloat { 16 * scale }
    static var xlarge: CGFloat { 20 * scale }
    static var xxlarge: CGFloat { 24 * scale }
}

enum FlowCornerRadius {
    static let compact: CGFloat = 6
    static let control: CGFloat = 8
    static let panel: CGFloat = 10
    static let sheet: CGFloat = 14
}

enum FlowTypography {
    static var screenTitle: Font { FlowTheme.interfaceFont(size: 22, weight: .bold) }
    static var sectionTitle: Font { FlowTheme.interfaceFont(size: 14, weight: .semibold) }
    static var control: Font { FlowTheme.interfaceFont(size: 11, weight: .medium) }
    static var metadata: Font { FlowTheme.interfaceFont(size: 9) }
    static let technical = Font.system(size: 9, weight: .semibold, design: .monospaced)
}

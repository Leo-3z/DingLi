import SwiftUI

enum AppTheme {
    private static var activeKind: AppThemeKind = .forest

    static func use(_ theme: AppThemeKind) {
        activeKind = theme
    }

    static var primary: Color {
        Color(hex: activeKind.primaryHex)
    }
    static var primaryPressed: Color {
        Color(hex: activeKind.primaryPressedHex)
    }
    static var coral: Color {
        Color(hex: activeKind.contactAccentHex)
    }
    static var blue: Color {
        Color(hex: activeKind.secondaryHex)
    }
    static let gold = Color(hex: "#AA7620")
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let elevated = Color(uiColor: .systemBackground)
    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = Color(uiColor: .secondaryLabel)
    static let textTertiary = Color(uiColor: .tertiaryLabel)
    static let separator = Color(uiColor: .separator)
    static let fill = Color(uiColor: .tertiarySystemFill)
}

extension Color {
    init(hex: String) {
        let fallback = (r: 0.14, g: 0.48, b: 0.39)
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        if value.count == 8 {
            value = String(value.suffix(6))
        }
        guard value.count == 6, let number = Int(value, radix: 16) else {
            self = Color(red: fallback.r, green: fallback.g, blue: fallback.b)
            return
        }
        self = Color(
            .sRGB,
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct PrimaryActionButtonStyle: ButtonStyle {
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 48)
            .padding(.horizontal, fullWidth ? 0 : 18)
            .background(configuration.isPressed ? AppTheme.primaryPressed : AppTheme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(AppTheme.primary)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 44)
            .padding(.horizontal, fullWidth ? 0 : 14)
            .background(configuration.isPressed ? AppTheme.primary.opacity(0.12) : AppTheme.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct IconActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(AppTheme.textPrimary)
            .frame(width: 40, height: 40)
            .background(configuration.isPressed ? AppTheme.fill.opacity(1.5) : AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppTheme.separator.opacity(0.35), lineWidth: 0.5)
            }
    }
}

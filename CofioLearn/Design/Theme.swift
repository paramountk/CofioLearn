import SwiftUI

/// Brand palette and shared styling for CofioLearn.
enum Theme {
    /// Primary brand colour — a deep "Welsh slate" indigo.
    static let brand = Color(hex: "#3B3BD6")
    static let brandDeep = Color(hex: "#1E1B6B")
    static let streak = Color(hex: "#F59E0B")
    static let success = Color(hex: "#10B981")
    static let star = Color(hex: "#FBBF24")
    static let danger = Color(hex: "#EF4444")

    /// Gradient used for hero surfaces.
    static let heroGradient = LinearGradient(
        colors: [brand, Color(hex: "#7C3AED")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// A gradient derived from a subject's accent colour.
    static func gradient(for color: Color) -> LinearGradient {
        LinearGradient(
            colors: [color, color.mix(with: .black, by: 0.35)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static let cardRadius: CGFloat = 22
}

extension Color {
    /// Creates a colour from a `#RRGGBB` hex string. Falls back to slate grey.
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            self = Color(red: 0.28, green: 0.33, blue: 0.41)
            return
        }
        self = Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

/// A soft, rounded surface used for cards and panels throughout the app.
struct SurfaceModifier: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.background.secondary, in: .rect(cornerRadius: Theme.cardRadius))
    }
}

extension View {
    func surface(padding: CGFloat = 16) -> some View {
        modifier(SurfaceModifier(padding: padding))
    }
}

/// Formats GBP prices the same way the web app did (fallback when StoreKit
/// products aren't loaded yet).
func formatGBP(_ value: Double) -> String {
    value.formatted(.currency(code: "GBP").locale(Locale(identifier: "en_GB")))
}

/// Formats seconds as "1h 12m" / "4m" / "30s".
func formatDuration(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m" }
    return "\(seconds)s"
}

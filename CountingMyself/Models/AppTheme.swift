import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// A night-time colour palette. Light blue and pastel purple accents over deep
/// blue backgrounds, with white / soft grey type.
struct AppTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let tagline: String
    let top: Color
    let bottom: Color
    let accent: Color
    let accentSecondary: Color
    let textPrimary: Color
    let textSecondary: Color
    let onAccent: Color
    let destructive: Color

    var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentSecondary], startPoint: .leading, endPoint: .trailing)
    }

    static let midnight = AppTheme(
        id: "midnight",
        name: "Midnight Blue",
        tagline: "Deep navy · light blue",
        top: Color(hex: 0x0C1A36),
        bottom: Color(hex: 0x060B18),
        accent: Color(hex: 0x7CC8FF),
        accentSecondary: Color(hex: 0xB9A7FF),
        textPrimary: Color(hex: 0xF4F8FF),
        textSecondary: Color(hex: 0x9CAECB),
        onAccent: Color(hex: 0x071225),
        destructive: Color(hex: 0xFF97AB)
    )

    static let indigo = AppTheme(
        id: "indigo",
        name: "Indigo Dusk",
        tagline: "Dark blue · periwinkle",
        top: Color(hex: 0x151D52),
        bottom: Color(hex: 0x090C24),
        accent: Color(hex: 0x8FD6FF),
        accentSecondary: Color(hex: 0xC3B5FF),
        textPrimary: Color(hex: 0xF3F5FF),
        textSecondary: Color(hex: 0xA4AFD8),
        onAccent: Color(hex: 0x0A1030),
        destructive: Color(hex: 0xFF9BB0)
    )

    static let lavender = AppTheme(
        id: "lavender",
        name: "Lavender Night",
        tagline: "Pastel purple · sky blue",
        top: Color(hex: 0x261C4C),
        bottom: Color(hex: 0x0F0B22),
        accent: Color(hex: 0xC7B8FF),
        accentSecondary: Color(hex: 0x8FD3FF),
        textPrimary: Color(hex: 0xF8F5FF),
        textSecondary: Color(hex: 0xB3AAD0),
        onAccent: Color(hex: 0x160F33),
        destructive: Color(hex: 0xFF9CB5)
    )

    static let arctic = AppTheme(
        id: "arctic",
        name: "Arctic Glow",
        tagline: "Teal night · ice blue",
        top: Color(hex: 0x082B3E),
        bottom: Color(hex: 0x05131F),
        accent: Color(hex: 0x8BE8FF),
        accentSecondary: Color(hex: 0xA9B9FF),
        textPrimary: Color(hex: 0xF1FBFF),
        textSecondary: Color(hex: 0x97B6C7),
        onAccent: Color(hex: 0x041722),
        destructive: Color(hex: 0xFF9AA8)
    )

    static let all: [AppTheme] = [.midnight, .indigo, .lavender, .arctic]

    static func theme(id: String) -> AppTheme {
        all.first { $0.id == id } ?? .midnight
    }
}

@MainActor
@Observable
final class ThemeManager {
    @ObservationIgnored private let defaults: UserDefaults
    private static let storageKey = "counting.themeID"

    var themeID: String

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.storageKey) ?? AppTheme.midnight.id
        self.themeID = AppTheme.theme(id: saved).id
    }

    var theme: AppTheme {
        AppTheme.theme(id: themeID)
    }

    func select(_ id: String) {
        let resolved = AppTheme.theme(id: id).id
        guard resolved != themeID else { return }
        themeID = resolved
        defaults.set(resolved, forKey: Self.storageKey)
    }
}

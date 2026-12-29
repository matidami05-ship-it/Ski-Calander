import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let sky: Color
    let ground: Color
    let card: Color
    let accent: Color
    let onAccent: Color
    let isLight: Bool

    var ink: Color { isLight ? Color(hex: 0x1C1B18) : .white }
    var quiet: Color { ink.opacity(0.68) }
    var line: Color { ink.opacity(0.12) }
    var scheme: ColorScheme { isLight ? .light : .dark }
    var background: LinearGradient { LinearGradient(colors: [sky, ground], startPoint: .top, endPoint: .bottom) }

    static let all: [Theme] = [
        Theme(id: "lake", name: "Lake", sky: Color(hex: 0x12386A), ground: Color(hex: 0x081A30), card: Color(hex: 0x1B4A84),
              accent: Color(hex: 0x6CCBFF), onAccent: Color(hex: 0x06182B), isLight: false),
        Theme(id: "pine", name: "Pine", sky: Color(hex: 0x12352B), ground: Color(hex: 0x091F19), card: Color(hex: 0x1D4F41),
              accent: Color(hex: 0xBDE86F), onAccent: Color(hex: 0x0B1F14), isLight: false),
        Theme(id: "ember", name: "Ember", sky: Color(hex: 0x43201F), ground: Color(hex: 0x220E12), card: Color(hex: 0x5C2D2D),
              accent: Color(hex: 0xFFB666), onAccent: Color(hex: 0x2A1206), isLight: false),
        Theme(id: "plum", name: "Plum", sky: Color(hex: 0x2F1F50), ground: Color(hex: 0x170E2A), card: Color(hex: 0x432E6D),
              accent: Color(hex: 0xE7B0FF), onAccent: Color(hex: 0x210F33), isLight: false),
        Theme(id: "night", name: "Night", sky: .black, ground: .black, card: Color(hex: 0x1D2025),
              accent: Color(hex: 0x6CCBFF), onAccent: Color(hex: 0x06182B), isLight: false),
        Theme(id: "snow", name: "Snow", sky: Color(hex: 0xF3F6F9), ground: Color(hex: 0xE3EAF1), card: .white,
              accent: Color(hex: 0x1463B8), onAccent: .white, isLight: true)
    ]
}

import SwiftUI

/// Dark design tokens from the product spec.
enum Theme {
    static let background = Color(hex: 0x090B10)
    static let surface = Color(hex: 0x121722)
    static let elevated = Color(hex: 0x1A2230)
    static let accent = Color(hex: 0x55A6FF)
    static let success = Color(hex: 0x36C98F)
    static let warning = Color(hex: 0xF5B84B)
    static let error = Color(hex: 0xFF6474)
    static let text = Color(hex: 0xF5F7FA)
    static let secondary = Color(hex: 0x8994A5)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

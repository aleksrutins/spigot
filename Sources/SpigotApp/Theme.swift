import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The Spigot safety-orange accent (the kit Accents/Orange value).
    static let spigotOrange = Color(hex: 0xFF5A1F)
    static let spigotGreen = Color(nsColor: .systemGreen)
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

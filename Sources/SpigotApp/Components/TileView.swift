import SpigotKit
import SwiftUI

extension Color {
    static let tilePalette: [Color] = [
        Color(hex: 0xFF7139), Color(hex: 0x5B5BD6), Color(hex: 0x111214),
        Color(hex: 0x177245), Color(hex: 0x1D5FD6), Color(hex: 0x6E6E73),
    ]
}

func tileColor(for token: String) -> Color {
    let sum = token.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    return Color.tilePalette[abs(sum) % Color.tilePalette.count]
}

struct TileView: View {
    let token: String
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(tileColor(for: token))
            Text(String(token.prefix(2)).uppercased())
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

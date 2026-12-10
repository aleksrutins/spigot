import SpigotKit
import SwiftUI

struct ChipView: View {
    var systemImage: String?
    var imageColor: Color = .spigotGreen
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(imageColor)
            }
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

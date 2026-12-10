import SpigotKit
import SwiftUI

struct DetailRowView: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .frame(width: 140, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
            Spacer()
        }
    }
}

/// Top-aligned empty state for the list columns. ContentUnavailableView
/// centers itself in the leftover height, which looks lost in a narrow

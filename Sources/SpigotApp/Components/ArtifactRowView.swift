import SpigotKit
import SwiftUI

struct ArtifactRowView: View {
    let name: String
    let kind: String
    var isExecutable: Bool = false

    /// SF Symbol describing what this artifact installs, replacing the
    /// generic checkmark that used to lead every row.
    private static func systemImage(for kind: String) -> String {
        switch kind {
        case "app": return "app.badge"
        case "pkg": return "shippingbox"
        case "binary", "command_wrapper": return "terminal"
        case "font": return "textformat"
        case "suite": return "folder"
        case "qlplugin": return "magnifyingglass"
        case "prefpane": return "gearshape"
        case "screen_saver": return "rectangle.on.rectangle"
        case "service": return "gearshape.2"
        case "dictionary": return "book"
        case "keyboard_layout": return "keyboard"
        case "input_method": return "character.bubble"
        case "colorpicker": return "eyedropper.halffull"
        case "audio_unit_plugin", "vst_plugin", "vst3_plugin": return "waveform"
        case "manpage": return "doc.text"
        case "bash_completion", "zsh_completion", "fish_completion",
             "generate_completions_from_executable": return "list.bullet.rectangle"
        case "installer": return "wrench.and.screwdriver"
        case "app_image": return "photo"
        case "artifact": return "doc"
        default: return "doc"
        }
    }

    private static func iconColor(for kind: String) -> Color {
        switch kind {
        case "app": return .spigotGreen
        case "binary", "command_wrapper": return Color(nsColor: .systemBlue)
        case "pkg", "installer": return .spigotOrange
        case "font": return Color(nsColor: .systemPurple)
        case "audio_unit_plugin", "vst_plugin", "vst3_plugin",
             "screen_saver", "colorpicker": return Color(nsColor: .systemPink)
        case "qlplugin": return Color(nsColor: .systemTeal)
        case "manpage", "dictionary", "bash_completion", "zsh_completion",
             "fish_completion", "generate_completions_from_executable": return .secondary
        default: return .secondary
        }
    }


    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Self.systemImage(for: kind))
                .font(.system(size: 14))
                .foregroundStyle(Self.iconColor(for: kind))
                .frame(width: 20)
            Text(name + (isExecutable ? "*" : ""))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            Text(kind)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlColor))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

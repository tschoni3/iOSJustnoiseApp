#if ECHO_ENABLED
import SwiftUI

struct EchoPill: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(primary ? EchoPalette.onAction : EchoPalette.ink)
            .background(primary ? EchoPalette.action : EchoPalette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(primary ? .clear : EchoPalette.line))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.42)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
    }
}
#endif

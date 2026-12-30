#if ECHO_ENABLED
import SwiftUI

extension EchoCard {
    var isDetour: Bool { index == 5 && title == "Der Umweg" }
    var design: EchoDiscovery? {
        if let event { return event.art }
        guard let locale = EchoLanguage(rawValue: language) else { return nil }
        return EchoDiscovery.allCases.first { $0.title(locale) == title }
    }
    var wash: Color { isDetour ? EchoPalette.rgb(0xF8E4C2) : EchoPalette.card(design?.rawValue ?? index) }
}
#endif

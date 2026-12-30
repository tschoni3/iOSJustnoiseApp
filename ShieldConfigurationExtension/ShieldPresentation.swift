import ManagedSettingsUI
import UIKit

enum ShieldPresentation {
    enum Item {
        case app(String?)
        case website(String?)

        var subject: String {
            let raw: String?
            let fallback: String
            switch self {
            case .app(let name): (raw, fallback) = (name, "This app")
            case .website(let domain): (raw, fallback) = (domain, "This website")
            }
            guard let raw else { return fallback }
            let name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return name.isEmpty ? fallback : "“\(name)”"
        }
    }

    static func swirl(in bundle: Bundle) -> UIImage? {
        UIImage(named: "ShieldSwirl", in: bundle, compatibleWith: nil)?.withRenderingMode(.alwaysOriginal)
    }

    static func configuration(
        for item: Item, icon: UIImage?, screenHeight: CGFloat, bodySize: CGFloat
    ) -> ShieldConfiguration {
        let subject = item.subject

        // Screen Time positions the swirl and button. Give the same short
        // paragraphs more room on tall displays unless the text needs to wrap.
        let spacious = screenHeight >= 812 && bodySize <= 17 && subject.count <= 22
        let gap = spacious ? "\n\n" : "\n"
        let message = gap + "\(subject) is currently zapped.\n"
            + gap + "Unzap your phone\nto use it again"

        return ShieldConfiguration(
            backgroundBlurStyle: .dark,
            backgroundColor: UIColor(white: 20 / 255, alpha: 1),
            icon: icon,
            title: .init(text: gap + "THIS IS\nJUSTNOISE.", color: .white),
            subtitle: .init(text: message, color: UIColor(white: 199 / 255, alpha: 1)),
            primaryButtonLabel: .init(text: "Be right back", color: UIColor(white: 13 / 255, alpha: 1)),
            primaryButtonBackgroundColor: .white
        )
    }
}

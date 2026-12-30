import ManagedSettings
import ManagedSettingsUI
import UIKit

final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private static let swirl = ShieldPresentation.swirl(in: Bundle(for: ShieldConfigurationExtension.self))

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        configuration(for: .app(application.localizedDisplayName))
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        configuration(shielding: application)
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        configuration(for: .website(webDomain.domain))
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        configuration(shielding: webDomain)
    }

    private func configuration(for item: ShieldPresentation.Item) -> ShieldConfiguration {
        ShieldPresentation.configuration(
            for: item, icon: Self.swirl,
            screenHeight: UIScreen.main.bounds.height,
            bodySize: UIFont.preferredFont(forTextStyle: .body).pointSize
        )
    }
}

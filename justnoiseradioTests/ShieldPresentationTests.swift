import ManagedSettingsUI
import UIKit
import XCTest

final class ShieldPresentationTests: XCTestCase {
    private func shield(
        _ item: ShieldPresentation.Item = .app("Viber"), height: CGFloat = 667, bodySize: CGFloat = 17
    ) -> ShieldConfiguration {
        ShieldPresentation.configuration(for: item, icon: nil, screenHeight: height, bodySize: bodySize)
    }

    func testEmbeddedShieldIncludesTheSwirl() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let config = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("ShieldConfigurationExtension.appex")))
        let swirl = try XCTUnwrap(ShieldPresentation.swirl(in: config))
        XCTAssertEqual(swirl.renderingMode, .alwaysOriginal)
        XCTAssertEqual(swirl.size.width / swirl.size.height, 362 / 271, accuracy: 0.01)
    }

    func testAppAndWebsiteNamesKeepTheirOwnFallbacks() {
        XCTAssertEqual(ShieldPresentation.Item.app(nil).subject, "This app")
        XCTAssertEqual(ShieldPresentation.Item.app("  \n ").subject, "This app")
        XCTAssertEqual(ShieldPresentation.Item.website("").subject, "This website")
        XCTAssertEqual(ShieldPresentation.Item.website(nil).subject, "This website")
        XCTAssertEqual(ShieldPresentation.Item.website(" example.com\n").subject, "“example.com”")
    }

    func testCompactMessageHasOnlyTheBlockedItemAndUnzapInstructions() {
        let config = shield(.app(" Viber\n "))
        XCTAssertEqual(
            config.subtitle?.text,
            "\n“Viber” is currently zapped.\n\nUnzap your phone\nto use it again"
        )
        XCTAssertEqual(config.title?.color, .white)
        XCTAssertNotEqual(config.subtitle?.color, config.title?.color)
    }

    func testTallDisplaysOnlyChangeSpacing() {
        let tall = shield(height: 852)
        XCTAssertEqual(tall.title?.text, "\n\nTHIS IS\nJUSTNOISE.")
        XCTAssertEqual(tall.subtitle?.text.split(separator: "\n"), shield().subtitle?.text.split(separator: "\n"))
        XCTAssertEqual(tall.primaryButtonLabel?.text, "Be right back")
        XCTAssertNil(tall.secondaryButtonLabel)
    }

    func testLongNamesAndLargeTextKeepTheInstructionsWithoutATimer() {
        let domain = "community.forum.example-long-site.com"
        for (config, name) in [(shield(.website(domain)), domain), (shield(bodySize: 24), "Viber")] {
            XCTAssertEqual(
                config.subtitle?.text,
                "\n“\(name)” is currently zapped.\n\nUnzap your phone\nto use it again"
            )
        }
    }

    func testSameHeadingAndOnlyBeRightBackAtEverySize() {
        for config in [shield(), shield(.website("example.com")), shield(bodySize: 24)] {
            XCTAssertEqual(config.title?.text, "\nTHIS IS\nJUSTNOISE.")
            XCTAssertEqual(config.primaryButtonLabel?.text, "Be right back")
            XCTAssertEqual(config.primaryButtonBackgroundColor, .white)
            XCTAssertNil(config.secondaryButtonLabel)
        }
    }
}

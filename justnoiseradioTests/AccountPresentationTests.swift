#if DEBUG
import AVFoundation
import SwiftUI
import XCTest
@testable import justnoiseradio

@MainActor
final class AccountPresentationTests: XCTestCase {
    func testWelcomeAfterPairing() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
        for (size, width, height) in [("standard", 393.0, 852.0), ("compact", 375.0, 667.0)] {
            let root = NavigationView { SignInView(isInitialSetup: true) }
                .environmentObject(SupabaseManager.shared)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.scenePhase, .active)
            let host = UIHostingController(rootView: root)
            host.overrideUserInterfaceStyle = .dark
            window.rootViewController = host
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(1_100))
            let view = try XCTUnwrap(host.view)
            capture(view, name: "welcome-" + size)
            XCTAssertTrue(textFields(in: view).isEmpty)

            let layer = playerLayer(in: view)
            if UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning ||
                ProcessInfo.processInfo.isLowPowerModeEnabled {
                XCTAssertNil(layer)
            } else {
                let player = try XCTUnwrap(layer?.player as? AVQueuePlayer)
                XCTAssertEqual(layer?.videoGravity, .resizeAspectFill)
                XCTAssertTrue(player.isMuted)
                XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)
                XCTAssertGreaterThan(player.items().count, 1, "The next loop must be queued")
                if size == "standard" {
                    let first = try XCTUnwrap(player.currentItem)
                    let duration = try await first.asset.load(.duration)
                    let nearEnd = duration - CMTime(seconds: 0.3, preferredTimescale: 600)
                    let seeked = await player.seek(to: nearEnd, toleranceBefore: .zero, toleranceAfter: .zero)
                    XCTAssertTrue(seeked)
                    for _ in 0..<30 where player.currentItem === first {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    XCTAssertNotNil(player.currentItem)
                    XCTAssertFalse(player.currentItem === first, "Playback must cross the loop boundary")
                    XCTAssertGreaterThan(player.rate, 0)
                }
            }
        }
    }

    func testWelcomeStillAppearsWithoutAPlayer() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: WelcomeBackdrop(live: false))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .milliseconds(350))
        let view = try XCTUnwrap(host.view)
        XCTAssertNil(playerLayer(in: view))
        capture(view, name: "welcome-still")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let area = CGRect(x: 0, y: 0, width: view.bounds.width, height: view.bounds.height * 0.4)
        let image = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            XCTAssertTrue(view.drawHierarchy(in: view.bounds, afterScreenUpdates: true))
        }
        let pixel = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
            bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        pixel.interpolationQuality = .high
        pixel.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertGreaterThan(try XCTUnwrap(pixel.data).load(as: UInt8.self), 40, "The sunrise should be visible")
    }

    func testWelcomeMediaIsLocalSilentPortrait() async throws {
        let poster = try XCTUnwrap(UIImage(named: "WelcomeMoments.jpg"))
        let url = try XCTUnwrap(Bundle.main.url(forResource: "WelcomeMoments", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        XCTAssertTrue(audio.isEmpty)
        XCTAssertEqual(video.count, 1)
        let track = try XCTUnwrap(video.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        let posterURL = try XCTUnwrap(Bundle.main.url(forResource: "WelcomeMoments", withExtension: "jpg"))
        let bytes = try [url, posterURL].reduce(0) {
            $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
        XCTAssertLessThan(bytes, 3_500_000, "Keep the combined welcome assets small")
        XCTAssertEqual(poster.size.width / poster.size.height, size.width / size.height, accuracy: 0.01)
    }

    private func playerLayer(in view: UIView) -> AVPlayerLayer? {
        if let layer = view.layer as? AVPlayerLayer { return layer }
        for child in view.subviews {
            if let layer = playerLayer(in: child) { return layer }
        }
        return nil
    }

    func testReturningLogin() async throws {
        try await checkForm(SignInView(), name: "login", passwordType: .password)
    }

    func testSignupFromLogin() async throws {
        try await checkForm(SignInView(previewingSignupFrom: .login), name: "signup", passwordType: .newPassword)
    }

    func testSignupAfterPairing() async throws {
        try await checkForm(SignInView(previewingSignupFrom: .connected), name: "paired", passwordType: .newPassword)
    }

    private func checkForm(_ form: SignInView, name: String, passwordType: UITextContentType) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        defer {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }

        let cases: [(String, CGFloat, CGFloat, DynamicTypeSize)] = [
            ("standard", 393, 852, .large), ("compact", 375, 667, .large),
            ("large-type", 390, 844, .accessibility2)
        ]
        for (size, width, height, type) in cases {
            let root = NavigationView { form }
                .environmentObject(SupabaseManager.shared)
                .environment(\.dynamicTypeSize, type)
                .environment(\.scenePhase, .active)
            let host = UIHostingController(rootView: root)
            host.overrideUserInterfaceStyle = .dark
            window.rootViewController = host
            // Dock to the real bottom edge so the keyboard covers the same area as on a phone.
            window.frame = CGRect(x: 0, y: scene.screen.bounds.maxY - height, width: width, height: height)
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(650))
            let view = try XCTUnwrap(host.view)
            let fields = textFields(in: view)
            let email = try XCTUnwrap(fields.first { $0.textContentType == .username })
            let password = try XCTUnwrap(fields.first { $0.textContentType == passwordType })
            XCTAssertEqual(email.keyboardType, .emailAddress)
            XCTAssertTrue(password.isSecureTextEntry)
            XCTAssertGreaterThan(password.convert(password.bounds, to: view).minY,
                                 email.convert(email.bounds, to: view).maxY)
            capture(view, name: name + "-" + size)

            if size == "large-type" { continue }
            XCTAssertTrue(password.becomeFirstResponder())
            try await Task.sleep(for: .milliseconds(750))
            XCTAssertTrue(password.isFirstResponder)
            let frame = password.convert(password.bounds, to: view)
            let keyboard = view.keyboardLayoutGuide.layoutFrame
            print("Account \(name) \(size) keyboard \(keyboard) field \(frame) bounds \(view.bounds)")
            // The input itself is inset by 16 points inside the visible field border.
            XCTAssertLessThanOrEqual(frame.maxY + 16, keyboard.minY + 1)
            XCTAssertGreaterThanOrEqual(frame.minY, view.safeAreaInsets.top)
            capture(view, name: name + "-" + size + "-focused")
            window.endEditing(true)
            try await Task.sleep(for: .milliseconds(400))
        }
    }

    private func textFields(in view: UIView) -> [UITextField] {
        if let field = view as? UITextField { return [field] }
        return view.subviews.flatMap { textFields(in: $0) }
    }

    private func capture(_ view: UIView, name: String) {
        view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            XCTAssertTrue(view.drawHierarchy(in: view.bounds, afterScreenUpdates: true), name)
        }
        let attachment = XCTAttachment(image: image, quality: .original)
        attachment.name = "auth-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif

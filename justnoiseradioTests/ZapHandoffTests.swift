#if JN_FIRST_SESSION_REVIEW && targetEnvironment(simulator)
import SwiftUI
import XCTest
@testable import justnoiseradio

/// Exercise the actual replacement of the live timeline. A static image of
/// either endpoint won't catch an outgoing confirmation that reappears.
final class ZapHandoffTests: XCTestCase {
    private struct Handoff: View {
        @State var done = false
        let login: ReviewLogin
        let advance: () -> Void

        var body: some View {
            ZStack {
                if done {
                    NavigationStack {
                        SignInView(isInitialSetup: true)
                            .environment(\.onboardingReviewLogin, login)
                    }
                } else {
                    ZapConnectionView(tint: .orange, freshScan: true, hasAccess: { true }) {
                        advance()
                        done = true
                    }
                }
            }
            .environmentObject(SupabaseManager.shared)
            .environment(\.scenePhase, .active)
            .preferredColorScheme(.dark)
        }
    }

    @MainActor
    func testConfirmationDoesNotReturnDuringSignIn() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let login = ReviewLogin(owner: UUID())
        defer { window.isHidden = true; window.rootViewController = nil; login.close() }
        let advanced = expectation(description: "Confirmation gives way to sign-in once")
        advanced.assertForOverFulfill = true
        let root = UIHostingController(rootView: Handoff(login: login) { advanced.fulfill() })
        window.rootViewController = root
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.isHidden = false

        func capture(_ name: String) throws -> [UInt8] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: false))
            }
            let shot = XCTAttachment(image: image, quality: .original)
            shot.name = "connection-" + name
            shot.lifetime = .keepAlways
            add(shot)
            let patch = try XCTUnwrap(image.cgImage?.cropping(to: CGRect(x: 45, y: 134, width: 300, height: 58)))
            let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 58, bitsPerComponent: 8,
                bytesPerRow: 300, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(patch, in: CGRect(x: 0, y: 0, width: 300, height: 58))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: pixels, count: 300 * 58))
        }

        try await Task.sleep(for: .seconds(2.2))
        // The film can have bright highlights. Look for contrast at the
        // same letter edges instead of assuming an empty black background.
        let title = try capture("confirmed")
        let edges = title.indices.filter { $0 % 300 < 294 && title[$0] > 160 && title[$0 + 6] < 60 }
        XCTAssertGreaterThan(edges.count, 100)
        await fulfillment(of: [advanced], timeout: 4)
        for delay in [80, 140, 180, 680] {
            try await Task.sleep(for: .milliseconds(delay))
            let frame = try capture("after-\(delay)")
            let contrast = edges.reduce(0) { $0 + Int(frame[$1]) - Int(frame[$1 + 6]) }
            XCTAssertLessThan(contrast, 30 * edges.count, "The connection title returned over sign-in")
        }
    }
}
#endif

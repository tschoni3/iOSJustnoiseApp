import FamilyControls
import SwiftUI

/// The system permission sheet may leave the scene inactive when its request returns.
/// A single tap can start at most one scan, and only after the scene is active again.
@MainActor
final class ZapAccessRequest: ObservableObject {
    @Published private(set) var requesting = false
    @Published private(set) var ready = false
    @Published var needsHelp = false

    func activateTapped(approved: () -> Bool, request: () async throws -> Void) async {
        guard !requesting, !ready, !Task.isCancelled else { return }
        requesting = true
        needsHelp = false
        defer { requesting = false }
        if !approved() {
            do {
                try await request()
            } catch {
                // Check the actual status below, including when the prompt was dismissed.
            }
        }
        guard !Task.isCancelled else { return }
        ready = approved()
        needsHelp = !ready
    }

    func consumeApproval(active: Bool, approved: Bool) -> Bool {
        guard ready, active else { return false }
        ready = false
        needsHelp = !approved
        return approved
    }

    func cancel() {
        ready = false
        needsHelp = false
    }
}

struct ZapAccessGate<Content: View>: View {
    let proceed: () -> Void
    @ViewBuilder var content: (_ activate: @escaping () -> Void) -> Content
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @StateObject private var access = ZapAccessRequest()
    @State private var request: Task<Void, Never>?

    private var canContinue: Bool { access.ready && phase == .active }

    var body: some View {
        content(activate)
            .disabled(access.requesting || access.ready)
            .task(id: canContinue) {
                guard canContinue, !Task.isCancelled, access.consumeApproval(
                    active: phase == .active, approved: AuthorizationCenter.shared.authorizationStatus.allowsBlocking
                ) else { return }
                proceed()
            }
            .onChange(of: phase) { _, phase in
                if phase == .background { cancel() }
            }
            .onDisappear(perform: cancel)
            .alert("Allow Screen Time access", isPresented: $access.needsHelp) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("JustNoise needs Screen Time to pause the apps you choose. You can try again or turn on access in Settings.")
            }
    }

    private func activate() {
        guard request == nil, !access.ready else { return }
        request = Task { @MainActor in
            defer { request = nil }
            let center = AuthorizationCenter.shared
            await access.activateTapped(
                approved: { center.authorizationStatus.allowsBlocking },
                request: { try await center.requestAuthorization(for: .individual) }
            )
        }
    }

    private func cancel() {
        request?.cancel()
        request = nil
        access.cancel()
    }
}

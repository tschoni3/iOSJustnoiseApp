import SwiftUI
import Supabase

extension Notification.Name {
    static let jnPasswordDidChange = Notification.Name("justnoise.passwordDidChange")
}

struct PasswordUpdateView: View {
    /// A one-time recovery code delivered by the URL router.
    let token: String?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var manager: SupabaseManager
    @State private var flow: PasswordRecovery?
    @State private var password = ""
    @State private var confirmation = ""
    @State private var pending = false
    @State private var updated = false
    @State private var expired = false
    @State private var message: LocalizedStringKey?
    @FocusState private var passwordFocused: Bool
    @FocusState private var confirmationFocused: Bool

    var body: some View {
        AccountScreen(tint: updated ? AccountTone.aqua : AccountTone.iris, back: nil) {
            Spacer(minLength: 30)
            if updated {
                AccountEmblem(symbol: "checkmark", tint: AccountTone.aqua)
                AccountHeading("Password updated.", body: "Use your new password to log in.")
                    .padding(.top, 40)
                Spacer(minLength: 40)
                AccountAction("Done") { dismiss() }
            } else if expired || token?.isEmpty != false {
                AccountEmblem(symbol: "envelope")
                AccountHeading("Request a new link.", body: "Open the latest password reset email on the device where you requested it.")
                    .padding(.top, 40)
                Spacer(minLength: 40)
                AccountAction("Back to login") { dismiss() }
            } else {
                AccountEmblem(symbol: "key")
                AccountHeading("Set a new password", body: "Use at least 6 characters.")
                    .padding(.top, 28)
                    .padding(.bottom, 40)
                AccountField(title: "New password", value: $password, kind: .newPassword, submitLabel: .next,
                             submit: { confirmationFocused = true }, focus: $passwordFocused)
                AccountField(title: "Confirm new password", value: $confirmation, kind: .newPassword,
                             submit: submit, focus: $confirmationFocused)
                    .padding(.top, 18)
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color(red: 1, green: 0.67, blue: 0.58))
                        .padding(.top, 14)
                }
                Spacer(minLength: 18)
                AccountLink("Cancel") { dismiss() }
                AccountAction("Update password", action: submit).padding(.top, 14)
            }
        }
        .disabled(pending)
        .overlay { if pending { AccountProgress() } }
        .interactiveDismissDisabled(pending)
        .onDisappear {
            flow?.discard()
            flow = nil
        }
    }

    private func submit() {
        guard let token, !pending else { return }
        guard password.isStrongPassword else {
            message = "Use at least 6 characters."
            return
        }
        guard password == confirmation else {
            message = "Passwords don’t match."
            return
        }
        passwordFocused = false
        confirmationFocused = false
        pending = true
        message = nil
        let recovery = flow ?? PasswordRecovery(code: token, manager: manager)
        flow = recovery
        Task { @MainActor in
            defer { pending = false }
            do {
                try await recovery.update(password: password)
                password = ""
                confirmation = ""
                updated = true
                NotificationCenter.default.post(name: .jnPasswordDidChange, object: nil)
            } catch PasswordRecovery.Failure.linkUnavailable {
                expired = true
            } catch let error as AuthError where error.errorCode == .samePassword || error.errorCode == .weakPassword {
                message = "Choose a stronger password you haven’t used before."
            } catch {
                message = "Couldn’t update your password. Check your connection and try again."
            }
        }
    }
}

#Preview("Update password") {
    PasswordUpdateView(token: "preview")
        .environmentObject(SupabaseManager.shared)
}

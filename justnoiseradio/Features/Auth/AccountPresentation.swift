import SwiftUI

enum AccountTone {
    static let aqua = JNOnboarding.mint
    static let iris = Color(red: 214 / 255, green: 206 / 255, blue: 250 / 255)
    static let detail = JNOnboarding.secondary
}

/// The same screen can sit inside the signed-out root or the password recovery cover.
/// A short viewport, a keyboard or large text turns the whole form into a scroll view.
struct AccountScreen<Content: View>: View {
    let tint: Color
    let back: (() -> Void)?
    var credentials = false
    var welcome = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = credentials ? 24 : (proxy.size.width < 365 ? 20 : 28)
            ScrollView {
                VStack(spacing: 0) {
                    if credentials || welcome {
                        JNStoryHeader(back: back, filmProgress: welcome ? 1 : 0)
                            .accessibilityHidden(welcome)
                    } else if let back {
                        JNBack(action: back)
                            .padding(.leading, inset - 13)
                            .padding(.top, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    content()
                        .padding(.horizontal, inset)
                }
                .padding(.bottom, credentials ? 10 : 22)
                .frame(maxWidth: credentials ? 480 : 492, minHeight: max(proxy.size.height, 0))
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .clipped()
        }
        .background {
            if welcome {
                WelcomeBackdrop(live: true)
            } else if credentials {
                JNStoryAtmosphere(page: .reclaim, tint: tint)
            } else {
                JNGlow(tint: tint)
            }
        }
        .foregroundStyle(.white)
        .tint(tint)
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct AccountHeading: View {
    let title: LocalizedStringKey
    let bodyText: LocalizedStringKey?

    init(_ title: LocalizedStringKey, body: LocalizedStringKey? = nil) {
        self.title = title
        self.bodyText = body
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.largeTitle.bold())
                .tracking(-1.1)
                .minimumScaleFactor(0.85)
                .accessibilityAddTraits(.isHeader)
                .jnAppear(0.08)
            if let bodyText {
                Text(bodyText)
                    .font(.body)
                    .lineSpacing(3)
                    .foregroundStyle(AccountTone.detail)
                    .jnAppear(0.25)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct AccountEmblem: View {
    let symbol: String
    var tint = AccountTone.iris
    var size: CGFloat = 82

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.40, weight: .regular))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.10), in: Circle())
            .overlay(Circle().strokeBorder(tint.opacity(0.45)))
            .background {
                Circle()
                    .fill(tint.opacity(0.14))
                    .blur(radius: 34)
                    .scaleEffect(1.35)
            }
            .accessibilityHidden(true)
            .jnAppear()
    }
}

struct AccountAction: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(JNPrimaryButton())
            .jnAppear(0.44)
    }
}

struct AccountLink: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct AccountField: View {
    let title: LocalizedStringKey
    @Binding var value: String
    var kind: UITextContentType
    var submitLabel: SubmitLabel = .done
    var submit: () -> Void
    @FocusState.Binding var focus: Bool
    var inline = false
    @State private var reveal = false
    @Environment(\.scenePhase) private var scene

    private var isPassword: Bool { kind == .password || kind == .newPassword }
    private var prompt: Text? { inline ? Text(title).foregroundColor(AccountTone.detail) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !inline {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.84))
                    .accessibilityHidden(true)
            }

            HStack(spacing: 0) {
                if inline {
                    Image(systemName: isPassword ? "lock" : "envelope")
                        .font(.body)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(focus ? AccountTone.aqua : AccountTone.detail)
                        .frame(width: 22)
                        .padding(.trailing, 12)
                        .accessibilityHidden(true)
                }
                Group {
                    if isPassword && !reveal {
                        SecureField("", text: $value, prompt: prompt)
                    } else {
                        TextField("", text: $value, prompt: prompt)
                    }
                }
                .accessibilityLabel(Text(title))
                .focused($focus)
                .font(.body.weight(.medium))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(kind)
                .keyboardType(isPassword ? .default : .emailAddress)
                .submitLabel(submitLabel)
                .onSubmit(submit)
                .padding(.vertical, 16)
                .padding(.trailing, isPassword ? 0 : 18)
                .privacySensitive()

                if isPassword {
                    Button {
                        reveal.toggle()
                    } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .foregroundStyle(AccountTone.detail)
                            .frame(width: 56, height: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(reveal ? Text("Hide password") : Text("Show password"))
                }
            }
            .padding(.leading, 18)
            .frame(minHeight: inline ? 56 : 60)
            .background(JNOnboarding.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(focus ? (inline ? AccountTone.aqua : AccountTone.iris) : Color.white.opacity(0.16))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { focus = true }
        }
        .onChange(of: scene) { _, phase in
            if phase != .active { reveal = false }
        }
    }
}

struct AccountProgress: View {
    var body: some View {
        ProgressView()
            .tint(.white)
            .padding(22)
            .background(.ultraThinMaterial, in: Circle())
            .accessibilityLabel("Please wait")
    }
}

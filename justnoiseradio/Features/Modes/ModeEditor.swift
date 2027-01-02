import SwiftUI
import FamilyControls
import ManagedSettings

/// Both the swatch and the editor use the same light as the mode on Home.
struct ModeLightSurface: View {
    let index: Int
    let compact: Bool

    var body: some View {
        let color = HomeLight.color(index)
        let shape = RoundedRectangle(cornerRadius: compact ? 16 : 36, style: .continuous)
        ZStack {
            shape.fill(Color(white: 0.045)
                .shadow(.inner(color: color.opacity(0.3), radius: compact ? 7 : 30))
                .shadow(.inner(color: color.opacity(0.4), radius: compact ? 2 : 7, y: -1)))
            EllipticalGradient(stops: [
                .init(color: color.mix(with: .white, by: 0.4), location: 0),
                .init(color: color, location: 0.28),
                .init(color: color.opacity(0.32), location: 0.62),
                .init(color: .clear, location: 1)
            ], center: UnitPoint(x: 0.5, y: 1.08), endRadiusFraction: compact ? 0.82 : 0.63)
            .opacity(compact ? 1 : 0.64)
            shape.strokeBorder(color.opacity(0.35))
        }
        .clipShape(shape)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ModeLightSwatch: View {
    let index: Int

    var body: some View {
        ModeLightSurface(index: index, compact: true)
            .frame(width: 48, height: 48)
    }
}

struct ModeTargetsCard: View {
    let selection: FamilyActivitySelection

    var body: some View {
        BlockedAppsCard(selection: selection, embeddedInRow: true)
            .padding(.trailing, 24)
            .background(Color(white: 0.165), in: RoundedRectangle(cornerRadius: 20))
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(white: 0.76))
                    .padding(.trailing, 14)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
    }
}

struct ModeEditor: View {
    let title: LocalizedStringKey
    let modeIndex: Int
    @Binding var name: String
    @Binding var selection: FamilyActivitySelection
    let cancel: () -> Void
    let save: () -> Void
    var delete: (() -> Void)? = nil
    var scheduleMode: SavedModeReference? = nil
    @State private var suggestions: [SuggestedApp<ApplicationToken>] = []

    private var isSaveDisabled: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty || !selection.hasBlockingTargets
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Name").font(.subheadline).foregroundStyle(Color(white: 0.76))
                            TextField("Enter mode name", text: $name)
                                .textInputAutocapitalization(.words)
                                .accessibilityLabel("Name")
                                .font(.headline)
                                .tint(HomeLight.color(modeIndex).mix(with: .white, by: 0.35))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(minHeight: 56)
                                .background(Color(white: 0.165), in: RoundedRectangle(cornerRadius: 20))
                        }
                        NavigationLink {
                            FamilyActivityPicker(selection: $selection)
                        } label: {
                            ModeTargetsCard(selection: selection)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Select apps to block")
                        SuggestedAppsSection(selection: $selection, suggestions: suggestions)
                        if let scheduleMode {
                            ModeScheduleRow(reference: scheduleMode, draftHasTargets: selection.hasBlockingTargets)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 28)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .background { ModeLightSurface(index: modeIndex, compact: false) }
                .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                .padding(.horizontal, 8)

                VStack(spacing: 4) {
                    Button("Save mode", action: save)
                        .buttonStyle(JNPrimaryButton())
                        .disabled(isSaveDisabled)
                        .opacity(isSaveDisabled ? 0.45 : 1)
                    if let delete {
                        Button(role: .destructive, action: delete) {
                            Text("Delete mode")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 1, green: 0.41, blue: 0.38))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color(white: 0.043).ignoresSafeArea())
            .modifier(SuggestedAppsLoader(suggestions: $suggestions))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel", systemImage: "xmark", action: cancel)
                        .labelStyle(.iconOnly)
                        .tint(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("New mode") {
    CreateModeView(isPresented: .constant(true))
        .environmentObject(NFCViewModel())
}

#Preview("Edit mode") {
    EditModeView(mode: Mode(name: "Deep work"))
        .environmentObject(NFCViewModel())
}

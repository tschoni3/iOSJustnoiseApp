import SwiftUI

/// Keep navigation attached to the saved mode, even while its name and targets are being edited.
struct SavedModeReference: Equatable {
    let owner: UUID
    let modeID: UUID

    func resolve(in model: NFCViewModel) -> Mode? {
        guard model.historyOwner == owner else { return nil }
        return model.modes.first { $0.id == modeID }
    }

    func canEdit(in model: NFCViewModel, defaults: UserDefaults = JNShared.suite) -> Bool {
        resolve(in: model) != nil && !model.scanningZap
            && FocusSessionTransition.canStart(in: defaults, local: model.isAppsBlocked)
    }

    func linked(_ schedules: [Schedule]) -> [Schedule] {
        schedules.filter { $0.modeId == modeID }
    }
}

struct ModeScheduleRow: View {
    let reference: SavedModeReference
    let draftHasTargets: Bool
    @EnvironmentObject private var model: NFCViewModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showList = false
    @State private var showDraft = false
    @State private var needsTargets = false

    var body: some View {
        Group {
            if model.scheduleStorageUnavailable {
                ScheduleReadFailure()
            } else {
                let count = reference.linked(model.schedules).count
                let value = count == 0 ? "None" : "\(count) linked"
                Button(action: open) {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.clock")
                        let layout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            Text("Schedule")
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            Text(value).font(.body).foregroundStyle(Color(white: 0.76))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(white: 0.76))
                    }
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(minHeight: 56)
                    .background(Color(white: 0.165), in: RoundedRectangle(cornerRadius: 20))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schedule")
                .accessibilityValue(Text(value))
                .accessibilityHint(count == 0 ? "Create a schedule" : "Show linked schedules")
                .accessibilityIdentifier("mode.schedule")
            }
        }
        .navigationDestination(isPresented: $showList) {
            SchedulesView(linkedMode: reference)
                .navigationTitle("Schedules")
                .navigationBarTitleDisplayMode(.large)
                .tint(.white)
        }
        .sheet(isPresented: $showDraft, onDismiss: {
            if reference.resolve(in: model) != nil { model.consumeScheduleFireMarkers() }
        }) {
            if reference.resolve(in: model) != nil {
                NewScheduleView(context: .mode(reference.modeID))
            }
        }
        .alert("Save your apps first", isPresented: $needsTargets) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose what to block and save this mode before creating a schedule.")
        }
    }

    private func open() {
        guard !model.scheduleStorageUnavailable, reference.canEdit(in: model),
              let saved = reference.resolve(in: model) else { return }
        if !reference.linked(model.schedules).isEmpty {
            // Even a mode in need of repair can have disabled links that the user needs to remove.
            showList = true
        } else if saved.selectedApps.hasBlockingTargets && draftHasTargets {
            showDraft = true
        } else {
            needsTargets = true
        }
    }
}

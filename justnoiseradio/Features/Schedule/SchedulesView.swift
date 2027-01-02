import SwiftUI
import FamilyControls

struct ScheduleReadFailure: View {
    @EnvironmentObject private var model: NFCViewModel

    var body: some View {
        VStack(spacing: 8) {
            Text("Couldn’t load your schedules")
                .font(.headline)
            Text("Your saved data is still on this device. Try loading it again before making changes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Try again") {
                model.loadSchedules()
                model.consumeScheduleFireMarkers()
            }
            .font(.headline)
            .frame(minHeight: 44)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal)
    }
}

/// A swipe reports offsets in the list as displayed. Resolve those rows against
/// the current account and schedule IDs before touching the unfiltered store.
struct ScheduleRows {
    let entries: [Schedule]
    private let owner: UUID?
    private let linkedMode: SavedModeReference?
    private let defaults: UserDefaults

    init(model: NFCViewModel, linkedMode: SavedModeReference?, defaults: UserDefaults = JNShared.suite) {
        self.owner = model.historyOwner
        self.linkedMode = linkedMode
        self.defaults = defaults
        entries = linkedMode?.linked(model.schedules) ?? model.schedules
    }

    func canChange(in model: NFCViewModel) -> Bool {
        guard let owner, owner == model.historyOwner, !model.scheduleStorageUnavailable else { return false }
        return linkedMode?.canEdit(in: model, defaults: defaults) ?? true
    }

    func index(of id: UUID, in model: NFCViewModel) -> Int? {
        guard canChange(in: model), let row = entries.first(where: { $0.id == id }) else { return nil }
        return model.schedules.firstIndex { $0.id == id && $0.modeId == row.modeId }
    }

    func delete(at offsets: IndexSet, in model: NFCViewModel) {
        let ids = offsets.compactMap { offset -> UUID? in
            guard entries.indices.contains(offset) else { return nil }
            let id = entries[offset].id
            return index(of: id, in: model) == nil ? nil : id
        }
        if !ids.isEmpty { model.deleteSchedules(byIDs: ids) }
    }
}

struct SchedulesView: View {
    var linkedMode: SavedModeReference? = nil
    @EnvironmentObject var nfcViewModel: NFCViewModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var authorization = AuthorizationCenter.shared
    @AppStorage(SharedKeys.activeScheduleIdKey, store: JNShared.suite) private var armedID = ""
    @AppStorage(SharedKeys.activeModeIdKey, store: JNShared.suite) private var armedModeID = ""
    @AppStorage(SharedKeys.plannedStartKey, store: JNShared.suite) private var plannedEpoch = 0
    @State private var showingNewMode = false
    @State private var showingNewSchedule = false
    @State private var editingSchedule: Schedule?
    @State private var needsTargets = false

    private var context: ScheduleEditorContext {
        if let linkedMode { return .mode(linkedMode.modeID) }
        return .schedules
    }

    private var hasTargets: Bool {
        guard let linkedMode else { return true }
        return linkedMode.resolve(in: nfcViewModel)?.selectedApps.hasBlockingTargets == true
    }

    // Use the time chosen by DeviceActivityBridge, including its lead time.
    // An armed ID on its own does not indicate that a schedule will run.
    private var next: (scheduleID: UUID, date: Date)? {
        guard authorization.authorizationStatus.allowsBlocking,
              !nfcViewModel.isAppsBlocked,
              let schedule = nfcViewModel.schedules.first(where: { $0.id.uuidString == armedID }),
              schedule.isEnabled, schedule.modeId.uuidString == armedModeID,
              let mode = nfcViewModel.modes.first(where: { $0.id == schedule.modeId }),
              mode.selectedApps.hasBlockingTargets else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(plannedEpoch))
        return date > Date() ? (schedule.id, date) : nil
    }

    var body: some View {
        Group {
            if let linkedMode, linkedMode.resolve(in: nfcViewModel) == nil {
                Color.clear.onAppear { dismiss() }
            } else if nfcViewModel.scheduleStorageUnavailable {
                ScrollView {
                    ScheduleReadFailure().padding(.vertical, 36)
                }
                .mainTabPanel()
                .padding(8)
            } else {
                list
            }
        }
        .sheet(isPresented: $showingNewMode) {
            CreateModeView(isPresented: $showingNewMode).environmentObject(nfcViewModel)
        }
        .sheet(isPresented: $showingNewSchedule, onDismiss: refresh) {
            NewScheduleView(context: context).environmentObject(nfcViewModel)
        }
        .sheet(item: $editingSchedule, onDismiss: refresh) { schedule in
            NewScheduleView(editingSchedule: schedule, context: context).environmentObject(nfcViewModel)
        }
        .alert("Save your apps first", isPresented: $needsTargets) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose what to block and save this mode before scheduling it.")
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        if let linkedMode, linkedMode.resolve(in: nfcViewModel) == nil { return }
        nfcViewModel.consumeScheduleFireMarkers()
        closeEmptyList()
    }

    private func closeEmptyList() {
        if let linkedMode, !nfcViewModel.scheduleStorageUnavailable,
           linkedMode.linked(nfcViewModel.schedules).isEmpty { dismiss() }
    }

    private var list: some View {
        let rows = ScheduleRows(model: nfcViewModel, linkedMode: linkedMode)
        return ScheduleListContent(
            schedules: rows.entries, modes: nfcViewModel.modes,
            authorized: authorization.authorizationStatus.allowsBlocking, next: linkedMode == nil ? next : nil,
            edit: { schedule in
                guard let index = rows.index(of: schedule.id, in: nfcViewModel) else { return }
                // A missing selection blocks Save in the editor, but Delete stays available.
                editingSchedule = nfcViewModel.schedules[index]
            },
            setEnabled: { id, enabled in
                guard let index = rows.index(of: id, in: nfcViewModel) else { return }
                guard !enabled || hasTargets else { needsTargets = true; return }
                handleToggle(at: index, newValue: enabled)
            },
            delete: { offsets in
                rows.delete(at: offsets, in: nfcViewModel)
                closeEmptyList()
            },
            add: {
                guard rows.canChange(in: nfcViewModel) else { return }
                guard hasTargets else { needsTargets = true; return }
                if nfcViewModel.modes.isEmpty {
                    showingNewMode = true
                } else {
                    showingNewSchedule = true
                }
            },
            linkedModeID: linkedMode?.modeID
        )
    }

    // MARK: - Toggle handling
    private func handleToggle(at idx: Int, newValue: Bool) {
        let schedule = nfcViewModel.schedules[idx]

        // If turning OFF the currently armed schedule while a session is running, defer disable until unblock.
        let activeIdStr = JNShared.suite.string(forKey: SharedKeys.activeScheduleIdKey)
        let isThisScheduleActive = (activeIdStr == schedule.id.uuidString)
        let isSessionRunning = nfcViewModel.isAppsBlocked
        if !newValue && isThisScheduleActive && isSessionRunning {
            nfcViewModel.pendingDisableScheduleId = schedule.id
            return
        }

        if newValue, let draft = ScheduleEditorTime.reviewWhenEnabling(schedule) {
            // Review expired one-offs and close repeats before persisting. Cancel leaves it off.
            editingSchedule = draft
        } else if newValue {
            // Enable → clear old fire stamp (so UI shows upcoming), persist, and LET REBALANCER PICK THE WINNER.
            nfcViewModel.schedules[idx].isEnabled = true
            nfcViewModel.clearLastFireIfRearming(schedule.id)
        } else {
            // Disable → persist; rebalancer will stop current and choose next (or clear if none).
            nfcViewModel.schedules[idx].isEnabled = false
        }
    }
}

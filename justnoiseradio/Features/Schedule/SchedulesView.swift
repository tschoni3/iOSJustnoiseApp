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

struct SchedulesView: View {
    @EnvironmentObject var nfcViewModel: NFCViewModel
    @ObservedObject private var authorization = AuthorizationCenter.shared
    @AppStorage(SharedKeys.activeScheduleIdKey, store: JNShared.suite) private var armedID = ""
    @AppStorage(SharedKeys.activeModeIdKey, store: JNShared.suite) private var armedModeID = ""
    @AppStorage(SharedKeys.plannedStartKey, store: JNShared.suite) private var plannedEpoch = 0
    @State private var showingNewMode = false
    @State private var showingNewSchedule = false
    @State private var editingSchedule: Schedule?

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
            if nfcViewModel.scheduleStorageUnavailable {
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
        .sheet(isPresented: $showingNewSchedule, onDismiss: {
            nfcViewModel.consumeScheduleFireMarkers()
        }) {
            NewScheduleView().environmentObject(nfcViewModel)
        }
        .sheet(item: $editingSchedule, onDismiss: {
            nfcViewModel.consumeScheduleFireMarkers()
        }) { schedule in
            NewScheduleView(editingSchedule: schedule).environmentObject(nfcViewModel)
        }
        .onAppear { nfcViewModel.consumeScheduleFireMarkers() }
    }

    private var list: some View {
        ScheduleListContent(
            schedules: nfcViewModel.schedules, modes: nfcViewModel.modes,
            authorized: authorization.authorizationStatus.allowsBlocking, next: next,
            edit: { editingSchedule = $0 }, setEnabled: handleToggle,
            delete: { nfcViewModel.deleteSchedule(at: $0) },
            add: {
                if nfcViewModel.modes.isEmpty {
                    showingNewMode = true
                } else {
                    showingNewSchedule = true
                }
            }
        )
    }

    // MARK: - Toggle handling
    private func handleToggle(scheduleId: UUID, newValue: Bool) {
        guard let idx = nfcViewModel.schedules.firstIndex(where: { $0.id == scheduleId }) else { return }
        let schedule = nfcViewModel.schedules[idx]

        // If turning OFF the currently armed schedule while a session is running, defer disable until unblock.
        let activeIdStr = JNShared.suite.string(forKey: SharedKeys.activeScheduleIdKey)
        let isThisScheduleActive = (activeIdStr == schedule.id.uuidString)
        let isSessionRunning = nfcViewModel.isAppsBlocked
        if !newValue && isThisScheduleActive && isSessionRunning {
            nfcViewModel.pendingDisableScheduleId = schedule.id
            return
        }

        if newValue, schedule.repeatWeekdays.isEmpty,
           schedule.date < ScheduleEditorTime().earliest {
            // An expired one-off needs a new, explicit date. Cancel leaves it off.
            var draft = schedule
            draft.isEnabled = true
            draft.lastFireDate = nil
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

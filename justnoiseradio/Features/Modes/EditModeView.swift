// EditModeView.swift

import SwiftUI
import FamilyControls

struct EditModeView: View {
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var nfcViewModel: NFCViewModel
    let mode: Mode
    let allowsScheduling: Bool
    @State private var owner: UUID?
    @State private var editedName: String
    @State private var selection: FamilyActivitySelection
    @State private var showDeleteConfirmation = false // Controls delete confirmation alert

    init(mode: Mode, allowsScheduling: Bool = true) {
        self.mode = mode
        self.allowsScheduling = allowsScheduling
        self._editedName = State(initialValue: mode.name)
        self._selection = State(initialValue: mode.selectedApps)
    }

    private var savedMode: SavedModeReference? {
        owner.map { SavedModeReference(owner: $0, modeID: mode.id) }
    }

    var body: some View {
        ModeEditor(title: "Edit mode",
                   modeIndex: nfcViewModel.modes.firstIndex(where: { $0.id == mode.id }) ?? 0,
                   name: $editedName, selection: $selection,
                   cancel: { presentationMode.wrappedValue.dismiss() },
                   save: saveChanges,
                   delete: { showDeleteConfirmation = true },
                   scheduleMode: allowsScheduling ? savedMode : nil)
        .onAppear {
            if owner == nil { owner = nfcViewModel.historyOwner }
        }
        .onChange(of: nfcViewModel.historyOwner) { _, _ in
            presentationMode.wrappedValue.dismiss()
        }
        .alert(isPresented: $showDeleteConfirmation) {
            if nfcViewModel.scheduleStorageUnavailable {
                return Alert(
                    title: Text("Couldn’t check your schedules"),
                    message: Text("Try loading your schedules again before deleting this mode."),
                    dismissButton: .default(Text("OK"))
                )
            }
            if let reason = nfcViewModel.deletionBlock(for: mode.id) {
                return Alert(
                    title: Text("Mode in use"),
                    message: Text(reason == .scheduled
                        ? "Choose another mode for each linked schedule or delete those schedules first."
                        : "End the active session before deleting this mode."),
                    dismissButton: .default(Text("OK"))
                )
            }
            return Alert(
                title: Text("Delete Mode"),
                message: Text("Are you sure you want to delete this mode? This action cannot be undone."),
                primaryButton: .destructive(Text("Delete")) {
                    deleteMode()
                },
                secondaryButton: .cancel()
            )
        }
    }

    // Save Changes to Mode
    private func saveChanges() {
        // A scheduled start can precede dismissal of the editor.
        guard let savedMode, savedMode.canEdit(in: nfcViewModel),
              var mode = savedMode.resolve(in: nfcViewModel) else { return }
        mode.name = editedName.trimmingCharacters(in: .whitespaces)
        mode.selectedApps = selection
        nfcViewModel.updateMode(mode) // Update mode in the view model
        presentationMode.wrappedValue.dismiss() // Close the screen
    }

    // Delete Mode from ViewModel
    private func deleteMode() {
        guard savedMode?.canEdit(in: nfcViewModel) == true else { return }
        do {
            try nfcViewModel.deleteMode(id: mode.id)
            presentationMode.wrappedValue.dismiss()
        } catch {
            // A schedule or session may have started while confirmation was open.
            DispatchQueue.main.async { showDeleteConfirmation = true }
        }
    }
}

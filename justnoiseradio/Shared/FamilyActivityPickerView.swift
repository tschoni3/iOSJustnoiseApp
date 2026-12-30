import SwiftUI
import FamilyControls

struct FamilyActivityPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Mode
    private let save: (Mode) -> Void

    init(mode: Mode, save: @escaping (Mode) -> Void) {
        _draft = State(initialValue: mode)
        self.save = save
    }

    var body: some View {
        NavigationView {
            FamilyActivityPicker(selection: $draft.selectedApps)
                .navigationTitle("Select to Block")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel", systemImage: "xmark") {
                            dismiss()
                        }
                        .labelStyle(.iconOnly)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Save", systemImage: "checkmark") {
                            save(draft)
                            dismiss()
                        }
                        .labelStyle(.iconOnly)
                        .disabled(isSelectionEmpty)
                    }
                }
        }
    }

    private var isSelectionEmpty: Bool {
        !draft.selectedApps.hasBlockingTargets
    }
}

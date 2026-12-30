// CreateModeView.swift

import SwiftUI
import FamilyControls

struct CreateModeView: View {
    @EnvironmentObject var nfcViewModel: NFCViewModel
    @Binding var isPresented: Bool
    @State private var modeName: String = ""
    @State private var selection = FamilyActivitySelection()

    var body: some View {
        ModeEditor(title: "New mode", modeIndex: nfcViewModel.modes.count,
                   name: $modeName, selection: $selection,
                   cancel: { isPresented = false }, save: {
            let newMode = Mode(name: modeName, selectedApps: selection)
            nfcViewModel.addMode(newMode)
            isPresented = false
        })
    }
}

import ChessBoard3D
import SwiftUI

/// Chess's preferences: board and piece styles, and how the board turns.
struct SettingsView: View {

    @AppStorage(SettingsKey.boardStyle) private var boardStyle = BoardStyle.default.rawValue
    @AppStorage(SettingsKey.pieceStyle) private var pieceStyle = BoardStyle.default.rawValue
    @AppStorage(SettingsKey.showsEdgeNotation) private var showsEdgeNotation = true
    @AppStorage(SettingsKey.turnsToSideToMove) private var turnsToSideToMove = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Picker("Board", selection: $boardStyle) {
                ForEach(BoardStyle.allCases, id: \.rawValue) { style in
                    Text(style.rawValue).tag(style.rawValue)
                }
            }
            Picker("Pieces", selection: $pieceStyle) {
                ForEach(BoardStyle.allCases, id: \.rawValue) { style in
                    Text(style.rawValue).tag(style.rawValue)
                }
            }
            Toggle("Show edge notation", isOn: $showsEdgeNotation)
            Toggle("Turn the board to the side to move when two people play", isOn: $turnsToSideToMove)
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 420)
        #else
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        #endif
    }
}

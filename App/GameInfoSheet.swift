import ChessCore
import ChessGame
import SwiftUI

/// Chess's Edit Game Info sheet: the event, the place and the players' names, which go into the
/// PGN header.
struct GameInfoSheet: View {

    let controller: GameController
    @Environment(\.dismiss) private var dismiss
    @State private var info: GameInfo

    init(controller: GameController) {
        self.controller = controller
        _info = State(initialValue: controller.game.info)
    }

    var body: some View {
        Form {
            TextField("Event", text: $info.event)
            TextField("City", text: $info.city)
            TextField("Country", text: $info.country)
            TextField("White", text: $info.white)
            TextField("Black", text: $info.black)
            if !info.date.isEmpty {
                LabeledContent("Started", value: "\(info.date) \(info.time)")
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 380)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("OK") {
                    controller.setInfo(info)
                    dismiss()
                }
            }
        }
    }
}

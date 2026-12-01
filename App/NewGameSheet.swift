import ChessCore
import ChessEngine
import ChessGame
import SwiftUI

/// Chess's new-game sheet: who plays, how strong the computer is, and the variant.
struct NewGameSheet: View {

    let session: GameSession
    @Environment(\.dismiss) private var dismiss

    @State private var players: Players
    @State private var level: Double
    @State private var variant = Variant.normal

    init(session: GameSession) {
        self.session = session
        _players = State(initialValue: session.controller.players)
        _level = State(initialValue: Double(session.controller.level.rawValue))
    }

    private static let pairings: [(String, Players)] = [
        ("Human vs. Computer", .humanVsEngine),
        ("Computer vs. Human", .engineVsHuman),
        ("Human vs. Human", .humanVsHuman),
        ("Computer vs. Computer", .engineVsEngine),
    ]

    var body: some View {
        Form {
            Picker("Players", selection: $players) {
                ForEach(Self.pairings, id: \.1) { name, pairing in
                    Text(name).tag(pairing)
                }
            }
            LabeledContent("Computer strength") {
                VStack(alignment: .leading) {
                    Slider(value: $level, in: 1...12, step: 1) {
                        Text("Computer strength")
                    } minimumValueLabel: {
                        Text("Faster")
                    } maximumValueLabel: {
                        Text("Stronger")
                    }
                    Text(strengthDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(!players.usesEngine)
            Picker("Variant", selection: $variant) {
                ForEach(Variant.allCases, id: \.self) { variant in
                    Text(variant.displayName)
                        .tag(variant)
                        .selectionDisabled(!variant.isSupported)
                }
            }
            if !Variant.allCases.allSatisfy(\.isSupported) {
                Text("Crazyhouse, Suicide and Losers are coming in a later version.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Start") {
                    let players = players
                    let level = EngineLevel(clamping: Int(level))
                    dismiss()
                    Task { await session.newGame(players: players, level: level) }
                }
            }
        }
    }

    private var strengthDescription: String {
        let level = EngineLevel(clamping: Int(level))
        let depth = "Looks \(level.searchDepth) moves ahead"
        return level.approximateSeconds > 0 ? "\(depth), about \(level.approximateSeconds) s per move" : depth
    }
}

extension Variant {
    var displayName: String {
        switch self {
        case .normal: "Normal"
        case .crazyhouse: "Crazyhouse"
        case .suicide: "Suicide"
        case .losers: "Losers"
        }
    }
}

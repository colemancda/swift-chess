import ChessCore
import ChessGame
import SwiftUI

/// Chess's game log: the players, then the moves in SAN, two to a row, and the result.
struct GameLogView: View {

    let controller: GameController

    private struct Row: Identifiable {
        let id: Int
        let number: Int
        let white: String
        let black: String
    }

    var body: some View {
        let game = controller.game
        let rows = Self.rows(for: game)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(name(game.info.white, kind: controller.players.white)) vs. \(name(game.info.black, kind: controller.players.black))")
                    .font(.headline)
                if !game.info.event.isEmpty {
                    Text(game.info.event)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            Divider()
            ScrollViewReader { proxy in
                List(rows) { row in
                    HStack {
                        Text("\(row.number).")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .trailing)
                        Text(row.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.black)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.body.monospaced())
                    .id(row.id)
                }
                .onChange(of: rows.count) { _, count in
                    if count > 0 {
                        proxy.scrollTo(count - 1, anchor: .bottom)
                    }
                }
            }
            if game.result != .undecided {
                Divider()
                Text(game.result.rawValue)
                    .font(.headline.monospaced())
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
        }
    }

    private func name(_ name: String, kind: PlayerKind) -> String {
        if !name.isEmpty { return name }
        return kind == .engine ? "Computer" : "Player"
    }

    /// Pairs the moves by move number, starting at the game's own move number and leaving
    /// White's half empty if Black moved first.
    private static func rows(for game: Game) -> [Row] {
        let sans = game.sanMoves
        var rows = [Row]()
        var index = 0
        var number = game.startPosition.fullmoveNumber
        if game.startPosition.sideToMove == .black, !sans.isEmpty {
            rows.append(Row(id: 0, number: number, white: "…", black: sans[0]))
            index = 1
            number += 1
        }
        while index < sans.count {
            let black = index + 1 < sans.count ? sans[index + 1] : ""
            rows.append(Row(id: rows.count, number: number, white: sans[index], black: black))
            index += 2
            number += 1
        }
        return rows
    }
}

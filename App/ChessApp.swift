import ChessCore
import ChessGame
import SwiftUI

/// SwiftChess: a document-based app with Chess's menus. On iOS the documents open from the
/// files browser, and the menus show on an iPad with a keyboard; the game's toolbar carries the
/// same commands for touch.
@main
struct ChessApp: App {

    var body: some Scene {
        DocumentGroup(newDocument: GameDocument()) { configuration in
            GameWindow(document: configuration.$document)
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 860)
        #endif
        .commands {
            GameCommands()
        }

        #if os(macOS)
        Settings {
            SettingsView()
        }
        #endif
    }
}

/// The Game, Moves and View menu items, as in Chess's MainMenu.xib.
struct GameCommands: Commands {

    @FocusedValue(\.gameSession) private var session: GameSession?
    @AppStorage(SettingsKey.showsEdgeNotation) private var showsEdgeNotation = true

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Divider()
            Button("New Game…") { session?.showsNewGameSheet = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(session == nil)
            Button("Edit Game Info…") { session?.showsInfoSheet = true }
                .keyboardShortcut("i")
                .disabled(session == nil)
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Take Back Move") { run { await $0.controller.takeBack() } }
                .keyboardShortcut("z")
                .disabled(!(session?.controller.canTakeBack ?? false))
        }

        CommandMenu("Moves") {
            Button("Take Back Move") { run { await $0.controller.takeBack() } }
                .disabled(!(session?.controller.canTakeBack ?? false))
            Divider()
            Button("Show Hint") { session?.controller.showHint() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(session?.controller.hint == nil)
            Toggle("Show Last Move", isOn: Binding(
                get: { session?.showsLastMove ?? true },
                set: { session?.showsLastMove = $0 }
            ))
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(session == nil)
            Divider()
            Button("Offer Draw") { run { await $0.controller.offerDraw() } }
                .disabled(session?.controller.state != .waitingForHuman)
            Button("Resign") { run { await $0.controller.resign() } }
                .disabled(session.map { $0.controller.game.isOver || !$0.controller.players.hasHuman } ?? true)
        }

        CommandGroup(after: .toolbar) {
            Toggle("Game Log", isOn: Binding(
                get: { session?.showsGameLog ?? false },
                set: { session?.showsGameLog = $0 }
            ))
            .keyboardShortcut("l", modifiers: [.command, .option])
            .disabled(session == nil)
            Toggle("Edge Notation", isOn: $showsEdgeNotation)
            #if os(macOS)
            Toggle("Floating Board", isOn: Binding(
                get: { session?.isFloating ?? false },
                set: { session?.isFloating = $0 }
            ))
            .disabled(session == nil)
            #endif
            Button("Flip Board") { session?.flip() }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(session == nil)
            Divider()
        }
    }

    private func run(_ action: @escaping @MainActor (GameSession) async -> Void) {
        guard let session else { return }
        Task { await action(session) }
    }
}

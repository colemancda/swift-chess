import AppKit
import ChessBoard3D
import ChessCore
import ChessEngine
import ChessGame
import SwiftUI

/// A document's window: the 3D board, the game log beside it, and the toolbar.
struct GameWindow: View {

    @Binding var document: GameDocument
    @State private var session: GameSession

    init(document: Binding<GameDocument>) {
        _document = document
        _session = State(initialValue: GameSession(file: document.wrappedValue.file))
    }

    var body: some View {
        let controller = session.controller
        ChessBoardView(
            board: session.board,
            interaction: BoardInteraction(
                squareClicked: { square in Task { await controller.select(square) } },
                pieceDropped: { from, to in Task { await controller.drop(from: from, to: to) } },
                inHandClicked: { piece in Task { await controller.selectInHand(piece.kind) } },
                inHandDropped: { piece, square in Task { await controller.dropFromHand(piece.kind, at: square) } }
            )
        )
        .ignoresSafeArea()
        .frame(minWidth: 480, minHeight: 400)
        .navigationSubtitle(session.status)
        .inspector(isPresented: $session.showsGameLog) {
            GameLogView(controller: controller)
                .inspectorColumnWidth(min: 200, ideal: 240, max: 360)
        }
        .toolbar { GameToolbar(session: session) }
        .sheet(isPresented: $session.showsNewGameSheet) {
            NewGameSheet(session: session)
        }
        .sheet(isPresented: $session.showsInfoSheet) {
            GameInfoSheet(controller: controller)
        }
        .confirmationDialog(
            "Promote the pawn to",
            isPresented: Binding(
                get: { controller.pendingPromotion != nil },
                set: { if !$0 { Task { await controller.completePromotion(nil) } } }
            )
        ) {
            ForEach(PieceKind.promotions, id: \.self) { kind in
                Button(kind.name) { Task { await controller.completePromotion(kind) } }
            }
        }
        .background(WindowAccessor { session.window = $0 })
        .focusedSceneValue(\.gameSession, session)
        .onChange(of: controller.file) { _, file in
            document.file = file
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            session.applySettings()
        }
        .task { await session.start() }
        .onDisappear { Task { await session.close() } }
    }
}

struct GameToolbar: ToolbarContent {

    let session: GameSession

    var body: some ToolbarContent {
        let controller = session.controller
        ToolbarItemGroup {
            Button("New Game", systemImage: "plus") { session.showsNewGameSheet = true }
                .help("Start a new game")
            Button("Take Back", systemImage: "arrow.uturn.backward") { Task { await controller.takeBack() } }
                .disabled(!controller.canTakeBack)
                .help("Take back your last move")
            Button("Hint", systemImage: "lightbulb") { controller.showHint() }
                .disabled(controller.hint == nil)
                .help("Show the move the computer expects")
            Button("Flip Board", systemImage: "arrow.triangle.2.circlepath") { session.flip() }
                .help("Look from the other side")
            Toggle(isOn: Binding(get: { session.showsGameLog }, set: { session.showsGameLog = $0 })) {
                Label("Game Log", systemImage: "list.number")
            }
            .help("Show or hide the game log")
        }
    }
}

/// Hands the hosting `NSWindow` to a closure, for window-level settings SwiftUI doesn't offer.
struct WindowAccessor: NSViewRepresentable {

    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { found(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { found(view.window) }
    }
}

extension FocusedValues {
    @Entry var gameSession: GameSession?
}

extension PieceKind {
    var name: String {
        switch self {
        case .king: "King"
        case .queen: "Queen"
        case .bishop: "Bishop"
        case .knight: "Knight"
        case .rook: "Rook"
        case .pawn: "Pawn"
        }
    }
}

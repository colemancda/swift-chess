import ChessBoard3D
import ChessCore
import ChessEngine
import ChessGame
import SwiftUI
#if os(macOS)
import AppKit
#endif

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
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 400)
        .navigationSubtitle(session.status)
        #else
        .overlay(alignment: .top) { StatusBadge(text: session.status) }
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .inspector(isPresented: $session.showsGameLog) {
            GameLogView(controller: controller)
                .inspectorColumnWidth(min: 200, ideal: 240, max: 360)
        }
        .toolbar { GameToolbar(session: session) }
        .sheet(isPresented: $session.showsNewGameSheet) {
            SheetContainer { NewGameSheet(session: session) }
        }
        .sheet(isPresented: $session.showsInfoSheet) {
            SheetContainer { GameInfoSheet(controller: controller) }
        }
        #if os(iOS)
        .sheet(isPresented: $session.showsSettings) {
            SheetContainer { SettingsView() }
        }
        #endif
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
        #if os(macOS)
        .background(WindowAccessor { session.window = $0 })
        #endif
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
        #if os(macOS)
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
        #else
        // iOS has no menu bar, so the Mac's menu items move here: the frequent ones as buttons,
        // the rest in the "⋯" menu.
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Take Back", systemImage: "arrow.uturn.backward") { Task { await controller.takeBack() } }
                .disabled(!controller.canTakeBack)
            Button("Hint", systemImage: "lightbulb") { controller.showHint() }
                .disabled(controller.hint == nil)
            Menu("More", systemImage: "ellipsis.circle") {
                Button("New Game…", systemImage: "plus") { session.showsNewGameSheet = true }
                Button("Game Info…", systemImage: "info.circle") { session.showsInfoSheet = true }
                Divider()
                Button("Offer Draw", systemImage: "equal.circle") { Task { await controller.offerDraw() } }
                    .disabled(controller.state != .waitingForHuman)
                Button("Resign", systemImage: "flag", role: .destructive) { Task { await controller.resign() } }
                    .disabled(controller.game.isOver || !controller.players.hasHuman)
                Divider()
                Toggle(isOn: Binding(get: { session.showsLastMove }, set: { session.showsLastMove = $0 })) {
                    Label("Show Last Move", systemImage: "arrow.up.right")
                }
                Toggle(isOn: Binding(get: { session.showsGameLog }, set: { session.showsGameLog = $0 })) {
                    Label("Game Log", systemImage: "list.number")
                }
                Button("Flip Board", systemImage: "arrow.triangle.2.circlepath") { session.flip() }
                Divider()
                Button("Settings…", systemImage: "gearshape") { session.showsSettings = true }
            }
        }
        #endif
    }
}

/// A sheet's content. On iOS its Cancel and OK buttons sit in a navigation bar, which a sheet
/// only has inside a navigation stack; the Mac shows them at the bottom of the sheet as it is.
struct SheetContainer<Content: View>: View {

    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        content
        #else
        // DocumentGroup's back button would otherwise show in the sheet's bar too.
        NavigationStack { content.navigationBarBackButtonHidden() }
        #endif
    }
}

#if os(iOS)
/// Whose move it is, or the result, over the top of the board: the Mac shows it under the
/// window's title.
struct StatusBadge: View {

    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .padding(.top, 8)
            .accessibilityAddTraits(.updatesFrequently)
    }
}
#endif

#if os(macOS)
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

#endif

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

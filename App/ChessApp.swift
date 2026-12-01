import ChessEngine
import SwiftUI

/// Placeholder app shell. It checks that the bundled sjeng helper runs inside
/// the app sandbox; the board, documents and menus come in later phases.
@main
struct ChessApp: App {
    var body: some Scene {
        WindowGroup {
            EngineCheckView()
        }
    }
}

struct EngineCheckView: View {
    @State private var status = "Starting engine…"

    var body: some View {
        Text(status)
            .padding()
            .frame(minWidth: 320, minHeight: 120)
            .task {
                status = await EngineCheck.run()
                print("EngineCheck:", status)
            }
    }
}

/// Starts the bundled engine with the app's opening book and configuration, asks for one move
/// and stops it.
enum EngineCheck {

    static func run() async -> String {
        let resources = ["normal.opn", "sjeng.rc"].compactMap {
            Bundle.main.url(forResource: $0, withExtension: nil)
        }
        do {
            let engine = SjengEngine(configuration: try .standard(resources: resources))
            try await engine.start()
            await engine.send([.new, .searchDepth(2), .go])
            for await event in engine.events {
                switch event {
                case let .move(move):
                    await engine.stop()
                    return "Engine replied: move \(move)"
                case .exited:
                    return "Engine exited without a move"
                default:
                    continue
                }
            }
            return "Engine gave no move"
        } catch {
            return "Engine failed to start: \(error)"
        }
    }
}

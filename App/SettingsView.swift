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
            #if os(iOS)
            // The Mac shows these in the About window's credits.
            Section {
                NavigationLink("Licences") { LicensesView() }
            } footer: {
                Text("A port of Apple’s Chess to Swift and SceneKit. Not affiliated with or endorsed by Apple.")
            }
            #endif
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

#if os(iOS)
/// The notices the iOS app carries: its own MIT licence and the Apple Sample Code License for
/// Chess's meshes, textures and styles. The iOS app contains no sjeng, so the GPL isn't here.
struct LicensesView: View {

    private struct Notice: Identifiable {
        let title: String
        let detail: String
        let file: String
        var id: String { file }
    }

    private static let notices = [
        Notice(title: "SwiftChess", detail: "MIT License", file: "LICENSE"),
        Notice(
            title: "Apple’s Chess",
            detail: "3D meshes, textures and styles from Chess-570.1, © Apple Inc., under the Apple Sample Code License",
            file: "Apple-Sample-Code.txt"
        ),
    ]

    var body: some View {
        List(Self.notices) { notice in
            NavigationLink {
                ScrollView {
                    Text(Self.text(of: notice.file))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .navigationTitle(notice.title)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title)
                    Text(notice.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Licences")
    }

    private static func text(of file: String) -> String {
        Bundle.main.url(forResource: file, withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Missing \(file)."
    }
}
#endif

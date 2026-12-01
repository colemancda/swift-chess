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
            }
    }
}

/// Launches `Contents/Helpers/sjeng`, asks for one move over xboard and quits it.
enum EngineCheck {

    static func run() async -> String {
        await Task.detached(priority: .userInitiated) {
            let result = check()
            print("EngineCheck:", result)
            return result
        }.value
    }

    private static func check() -> String {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/sjeng")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            return "Engine helper not found"
        }
        do {
            // sjeng writes its learning files to its working directory,
            // which must be inside the app's container.
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("engine", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let process = Process()
            let input = Pipe()
            let output = Pipe()
            process.executableURL = helper
            process.currentDirectoryURL = directory
            process.standardInput = input
            process.standardOutput = output
            try process.run()

            input.fileHandleForWriting.write(Data("xboard\nnew\nsd 2\ngo\n".utf8))
            var text = ""
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                let data = output.fileHandleForReading.availableData
                if data.isEmpty { break }
                text += String(decoding: data, as: UTF8.self)
                if let line = text.split(separator: "\n").first(where: { $0.hasPrefix("move ") }) {
                    input.fileHandleForWriting.write(Data("quit\n".utf8))
                    process.waitUntilExit()
                    return "Engine replied: \(line)"
                }
            }
            process.terminate()
            return "Engine gave no move"
        } catch {
            return "Engine failed to start: \(error.localizedDescription)"
        }
    }
}

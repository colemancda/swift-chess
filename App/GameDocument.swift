import ChessCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// The app's own game files: `GameFile` as JSON.
    static let swiftChessGame = UTType(exportedAs: "com.colemancda.chess.game")
    /// PGN, under the identifier Apple's Chess declares for it.
    static let pgn = UTType(importedAs: "com.apple.chess.pgn")
    /// Apple Chess's own `.game` property lists, which can be opened but not saved.
    static let chessAppGame = UTType(importedAs: "com.apple.chess.game")
}

/// A game document. It saves as the app's own format or as PGN, and opens both plus Apple
/// Chess's `.game` files.
struct GameDocument: FileDocument {

    static let readableContentTypes: [UTType] = [.swiftChessGame, .pgn, .chessAppGame]
    static let writableContentTypes: [UTType] = [.swiftChessGame, .pgn]

    var file: GameFile

    init(file: GameFile = GameDocument.newGame()) {
        self.file = file
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        do {
            switch configuration.contentType {
            case .pgn:
                file = try GameFile(pgn: String(decoding: data, as: UTF8.self))
            case .chessAppGame:
                file = try GameFile(chessAppGame: data)
            default:
                file = try GameFile(data: data)
            }
        } catch {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedFailureReasonErrorKey: String(describing: error)])
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data: Data
        if configuration.contentType == .pgn {
            data = Data(file.pgn().utf8)
        } else {
            data = try file.data()
        }
        return FileWrapper(regularFileWithContents: data)
    }

    /// A new game against the computer, stamped with today's date and time as Chess does.
    static func newGame() -> GameFile {
        var game = (try? Game()) ?? { fatalError("A standard game always starts") }()
        game.info = GameInfo.now()
        return GameFile(game: game, white: .human, black: .engine, engineLevel: EngineLevelDefault.value)
    }
}

/// The engine level for new documents, kept in settings.
enum EngineLevelDefault {
    static var value: Int {
        let stored = UserDefaults.standard.integer(forKey: SettingsKey.engineLevel)
        return stored == 0 ? 5 : stored
    }
}

extension GameInfo {
    /// Details for a game starting now, with the local user as the human player.
    static func now() -> GameInfo {
        let date = Date()
        let day = DateFormatter()
        day.dateFormat = "yyyy.MM.dd"
        let time = DateFormatter()
        time.dateFormat = "HH:mm:ss"
        return GameInfo(event: "Casual Game", date: day.string(from: date), time: time.string(from: date))
    }
}

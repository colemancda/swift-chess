// Standard Algebraic Notation, as used in PGN and the game log.

extension Position {

    /// The move in SAN, such as "Nbd7", "exd6", "e8=Q+" or "O-O#". The move must be legal.
    public func san(for move: Move) -> String {
        let moves = legalMoves()
        return san(for: move, legalMoves: moves)
    }

    func san(for move: Move, legalMoves moves: [Move]) -> String {
        var text: String
        switch move {
        case let .drop(kind, at):
            text = (kind == .pawn ? "" : String(kind.letter)) + "@" + at.name
        case let .move(from, to, promotion):
            guard let piece = self[from] else {
                return move.coordinate
            }
            if piece.kind == .king, abs(to.file - from.file) == 2 {
                text = to.file == 6 ? "O-O" : "O-O-O"
            } else if piece.kind == .pawn {
                text = ""
                if from.file != to.file {
                    text.append(from.fileLetter)
                    text += "x"
                }
                text += to.name
                if let promotion {
                    text += "=" + String(promotion.letter)
                }
            } else {
                text = String(piece.kind.letter)
                text += disambiguation(for: from, to: to, kind: piece.kind, legalMoves: moves)
                if self[to] != nil {
                    text += "x"
                }
                text += to.name
            }
        }
        let next = applyingUnchecked(move)
        if next.isCheck {
            text += next.legalMoves().isEmpty ? "#" : "+"
        }
        return text
    }

    /// The file, rank or both needed to tell this piece apart from others of its kind that can
    /// reach the same square.
    private func disambiguation(for from: Square, to: Square, kind: PieceKind, legalMoves moves: [Move]) -> String {
        let rivals = moves.compactMap { move -> Square? in
            guard case let .move(other, otherTo, _) = move,
                  other != from, otherTo == to,
                  self[other]?.kind == kind else {
                return nil
            }
            return other
        }
        guard !rivals.isEmpty else { return "" }
        if !rivals.contains(where: { $0.file == from.file }) {
            return String(from.fileLetter)
        }
        if !rivals.contains(where: { $0.rank == from.rank }) {
            return String(from.rankDigit)
        }
        return from.name
    }

    /// Reads a move in SAN. It accepts common variations: "0-0" for castling, a promotion without
    /// "=", and trailing "+", "#", "!" or "?" marks.
    public func move(fromSAN san: String) throws(ChessError) -> Move {
        var text = String(san.trimmingWhitespace())
        while let last = text.last, "+#!?".contains(last) {
            text.removeLast()
        }
        let moves = legalMoves()

        if text == "O-O" || text == "0-0" || text == "O-O-O" || text == "0-0-0" {
            let file = text.count == 3 ? 6 : 2
            let match = moves.first { move in
                guard case let .move(from, to, _) = move else { return false }
                return self[from]?.kind == .king && from.file == 4 && to.file == file
            }
            guard let match else { throw .invalidSAN(san) }
            return match
        }

        var characters = Array(text)
        guard characters.count >= 2 else { throw .invalidSAN(san) }

        // Drop, as in Crazyhouse: "N@e4" or "@e4" for a pawn.
        if let at = characters.firstIndex(of: "@") {
            let letter = characters[..<at]
            let kind = letter.first.flatMap { PieceKind(letter: $0) } ?? .pawn
            guard letter.count <= 1, let square = Square(String(characters[(at + 1)...])) else {
                throw .invalidSAN(san)
            }
            let drop = Move.drop(kind, at: square)
            guard moves.contains(drop) else { throw .invalidSAN(san) }
            return drop
        }

        // Promotion: "e8=Q" or "e8Q".
        var promotion: PieceKind?
        if let last = characters.last, last.isLetter, last.isUppercase, let kind = PieceKind(letter: last) {
            promotion = kind
            characters.removeLast()
            if characters.last == "=" {
                characters.removeLast()
            }
        }

        // The piece letter is uppercase; a lowercase first letter is a pawn's file.
        var kind = PieceKind.pawn
        if let first = characters.first, first.isUppercase, let pieceKind = PieceKind(letter: first) {
            kind = pieceKind
            characters.removeFirst()
        }

        guard characters.count >= 2, let destination = Square(String(characters.suffix(2))) else {
            throw .invalidSAN(san)
        }
        let qualifiers = characters.dropLast(2).filter { $0 != "x" && $0 != "-" && $0 != ":" }
        var fromFile: Int?
        var fromRank: Int?
        for qualifier in qualifiers {
            if let ascii = qualifier.asciiValue, (97...104).contains(ascii) {
                fromFile = Int(ascii) - 97
            } else if let digit = qualifier.wholeNumberValue, (1...8).contains(digit) {
                fromRank = digit - 1
            } else {
                throw .invalidSAN(san)
            }
        }

        let matches = moves.filter { move in
            guard case let .move(from, to, movePromotion) = move,
                  to == destination,
                  self[from]?.kind == kind,
                  movePromotion == promotion || (kind != .pawn && movePromotion == nil) else {
                return false
            }
            if let fromFile, from.file != fromFile { return false }
            if let fromRank, from.rank != fromRank { return false }
            return true
        }
        switch matches.count {
        case 1:
            return matches[0]
        case 0:
            throw .invalidSAN(san)
        default:
            throw .ambiguousSAN(san)
        }
    }
}

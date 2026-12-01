#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import ChessCore
import SceneKit

/// Crazyhouse: the pieces each side holds, standing beside the board as in Chess's Metal view
/// (MBCBoardMTLView.mm): one column at x = 55, White's toward White (+z) and Black's toward
/// Black, with a count when more than one of a kind is held.
@MainActor
final class HandShelf {

    /// The order of the slots outward from the middle of the board.
    static let order: [PieceKind] = [.pawn, .knight, .bishop, .rook, .queen]

    /// The shelf's distance from the board's center (`kInHandPieceXMTL`).
    static let x: Float = 55

    let node = SCNNode()
    private var slots = [Piece: Slot]()
    private var selectionRing: SCNNode?

    private final class Slot {
        let holder = SCNNode()
        let piece: SCNNode
        let label: SCNNode
        let text: SCNText

        init(piece: SCNNode, text: SCNText) {
            self.piece = piece
            self.text = text
            self.label = SCNNode(geometry: text)
            holder.addChildNode(piece)
            holder.addChildNode(label)
        }
    }

    /// The center of a slot on the board plane.
    static func position(of piece: Piece) -> SIMD3<Float> {
        let index = Float(order.firstIndex(of: piece.kind) ?? 0)
        let z = 7 + index * 8
        return SIMD3(x, 0, piece.color == .white ? z : -z)
    }

    /// Shows the holdings of a Crazyhouse position, or nothing for the other variants.
    func update(_ position: Position, makeNode: (Piece) -> SCNNode) {
        node.isHidden = position.variant != .crazyhouse
        for color in PieceColor.allCases {
            for kind in Self.order {
                let piece = Piece(color, kind)
                let count = position.variant == .crazyhouse ? position.countInHand(piece) : 0
                let slot = slots[piece] ?? makeSlot(piece, makeNode: makeNode)
                slot.holder.isHidden = count == 0
                slot.label.isHidden = count < 2
                slot.text.string = "\(count)"
                slot.piece.position = SCNVector3(Self.position(of: piece))
                slot.piece.opacity = 1
            }
        }
    }

    /// The piece a hit node belongs to, if it is on the shelf.
    func piece(for hit: SCNNode) -> Piece? {
        var current: SCNNode? = hit
        while let candidate = current {
            if let entry = slots.first(where: { $0.value.piece === candidate }) {
                return entry.key
            }
            current = candidate.parent
        }
        return nil
    }

    /// The node showing a held piece, for dragging.
    func pieceNode(for piece: Piece) -> SCNNode? {
        guard let slot = slots[piece], !slot.holder.isHidden else { return nil }
        return slot.piece
    }

    /// Marks the selected held piece with a ring.
    func select(_ piece: Piece?, ring: (SIMD3<Float>, PieceKind) -> SCNNode) {
        selectionRing?.removeFromParentNode()
        selectionRing = nil
        guard let piece, slots[piece]?.holder.isHidden == false else { return }
        let node = ring(Self.position(of: piece), piece.kind)
        self.node.addChildNode(node)
        selectionRing = node
    }

    private func makeSlot(_ piece: Piece, makeNode: (Piece) -> SCNNode) -> Slot {
        let pieceNode = makeNode(piece)
        pieceNode.scale = SCNVector3(0.95, 0.95, 0.95)
        let text = SCNText(string: "", extrusionDepth: 0)
        text.font = NSFont.systemFont(ofSize: 4, weight: .semibold)
        text.flatness = 0.1
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor(calibratedWhite: 0.12, alpha: 1)
        text.materials = [material]
        let slot = Slot(piece: pieceNode, text: text)
        let center = Self.position(of: piece)
        slot.label.position = SCNVector3(center.x + 4.5, 2, center.z + 2)
        slot.label.constraints = [SCNBillboardConstraint()]
        node.addChildNode(slot.holder)
        slots[piece] = slot
        return slot
    }
}
#endif

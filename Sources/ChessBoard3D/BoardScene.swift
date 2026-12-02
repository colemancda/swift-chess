#if canImport(SceneKit)
import ChessCore
import SceneKit

/// The 3D chess board: Apple Chess's board, pieces and lighting in SceneKit.
///
/// It shows a `Position` and animates moves into it. Overlays mark a selected piece, legal
/// targets, a king in check, and the last and hinted moves as arrows. Game logic stays outside:
/// whoever owns the game tells the board what to show and listens to the view for clicks.
@MainActor
public final class ChessBoardScene {

    /// Category bits for hit testing.
    public struct Category {
        public static let board = 1 << 1
        public static let piece = 1 << 2
    }

    public let scene = SCNScene()
    public let camera: CameraRig

    /// The position the pieces show.
    public private(set) var position: Position

    /// The look of the board.
    public var style: BoardStyle {
        didSet {
            guard style != oldValue else { return }
            boardNode.geometry?.materials = [Materials.board(style: style)]
        }
    }

    /// The look of the pieces, which Chess lets you choose apart from the board.
    public var pieceStyle: BoardStyle {
        didSet {
            guard pieceStyle != oldValue else { return }
            for (piece, geometry) in pieceGeometries {
                geometry.materials = [Materials.piece(piece.kind, color: piece.color, style: pieceStyle)]
            }
        }
    }

    /// The square of the selected piece, marked with a ring.
    public var selectedSquare: Square? {
        didSet { updateSelection() }
    }

    /// Crazyhouse: the held piece picked to drop, marked with a ring on the shelf.
    public var selectedInHand: Piece? {
        didSet { shelf.select(selectedInHand) { [unowned self] center, kind in ring(at: center, radius: BoardLayout.selectionRadius(for: kind), color: .white, height: 0.35) } }
    }

    /// Squares the selected piece can move to, marked with dots, or rings on captures.
    public var targetSquares: Set<Square> = [] {
        didSet { updateTargets() }
    }

    /// The square of a king in check, marked in red.
    public var checkSquare: Square? {
        didSet { updateCheck() }
    }

    /// The last move, drawn as an arrow in the mover's color.
    public var lastMove: Move? {
        didSet { updateLastMoveArrow() }
    }

    /// A suggested move, drawn as a pulsing blue arrow.
    public var hintMove: Move? {
        didSet { updateHintArrow() }
    }

    /// Whether file letters and rank numbers are shown on the frame.
    public var showsEdgeNotation = true {
        didSet { notationNode.isHidden = !showsEdgeNotation }
    }

    private let boardNode = SCNNode()
    private let piecesNode = SCNNode()
    private let overlaysNode = SCNNode()
    private let notationNode = SCNNode()
    let shelf = HandShelf()
    private var pieceNodes = [Square: PieceNode]()
    private var pieceGeometries = [Piece: SCNGeometry]()
    private var shadowGeometries = [PieceKind: SCNGeometry]()
    private var selectionNode: SCNNode?
    private var targetNodes = [SCNNode]()
    private var checkNode: SCNNode?
    private var lastMoveNode: SCNNode?
    private var hintNode: SCNNode?
    private var labelsFaceBlack = false

    public init(position: Position = .standard, style: BoardStyle = .default, pieceStyle: BoardStyle? = nil) throws {
        self.position = position
        self.style = style
        self.pieceStyle = pieceStyle ?? style
        camera = CameraRig()
        try buildScene()
        show(position)
    }

    // MARK: Pieces

    /// Shows a position without animation. Pieces already on the right squares stay; any piece
    /// that was dragged away is put back.
    public func show(_ position: Position) {
        self.position = position
        var wanted = [Square: Piece]()
        for (square, piece) in position.pieces {
            wanted[square] = piece
        }
        for (square, node) in pieceNodes where wanted[square] != node.piece {
            node.removeFromParentNode()
            pieceNodes[square] = nil
        }
        for (square, piece) in wanted where pieceNodes[square] == nil {
            let node = makePieceNode(piece)
            piecesNode.addChildNode(node)
            pieceNodes[square] = node
        }
        for (square, node) in pieceNodes {
            node.removeAllActions()
            node.opacity = 1
            node.position = SCNVector3(BoardLayout.center(of: square))
        }
        shelf.update(position) { makePieceNode($0) }
        if let held = selectedInHand, position.countInHand(held) == 0 {
            selectedInHand = nil
        }
        selectedSquare = selectedSquare.flatMap { position[$0] == nil ? nil : $0 }
    }

    /// Animates a legal move from the current position, then shows the resulting position.
    /// The moving piece slides, a knight hops, captured pieces fade, a castling rook follows the
    /// king, and a promoted pawn becomes its new piece.
    public func animate(_ move: Move, duration: TimeInterval = 0.3) async {
        guard let next = try? position.applying(move) else { return }
        var animations = [(SCNNode, SCNAction)]()

        switch move {
        case let .move(from, to, _):
            guard let mover = pieceNodes[from] else { break }
            var capturedSquare: Square? = position[to] == nil ? nil : to
            if mover.piece.kind == .pawn, from.file != to.file, position[to] == nil {
                capturedSquare = Square(file: to.file, rank: from.rank)
            }
            if let capturedSquare, let captured = pieceNodes.removeValue(forKey: capturedSquare) {
                let fade = SCNAction.sequence([
                    .wait(duration: duration * 0.5),
                    .fadeOut(duration: duration * 0.5),
                    .removeFromParentNode(),
                ])
                animations.append((captured, fade))
            }
            pieceNodes[from] = nil
            pieceNodes[to] = mover
            animations.append((mover, slide(mover.piece, from: from, to: to, duration: duration)))

            if mover.piece.kind == .king, abs(to.file - from.file) == 2 {
                let rookFrom = Square(file: to.file == 6 ? 7 : 0, rank: from.rank)!
                let rookTo = Square(file: to.file == 6 ? 5 : 3, rank: from.rank)!
                if let rook = pieceNodes.removeValue(forKey: rookFrom) {
                    pieceNodes[rookTo] = rook
                    animations.append((rook, slide(rook.piece, from: rookFrom, to: rookTo, duration: duration)))
                }
            }
        case let .drop(kind, at):
            // The dropped piece slides in from its place on the shelf.
            let piece = Piece(position.sideToMove, kind)
            let node = makePieceNode(piece)
            node.position = SCNVector3(HandShelf.position(of: piece))
            piecesNode.addChildNode(node)
            pieceNodes[at] = node
            shelf.pieceNode(for: piece)?.opacity = position.countInHand(piece) > 1 ? 1 : 0
            let slide = SCNAction.move(to: SCNVector3(BoardLayout.center(of: at)), duration: duration)
            slide.timingMode = .easeInEaseOut
            animations.append((node, slide))
        }

        // Every animation of a move lasts `duration`. SceneKit only advances actions while a view
        // renders the scene, so wait for the time itself rather than for the actions: then
        // `show` settles every piece even if nothing was drawn meanwhile.
        for (node, action) in animations {
            node.runAction(action, completionHandler: nil)
        }
        try? await Task.sleep(for: .seconds(duration))
        show(next)
    }

    /// Crazyhouse: the held piece a hit node belongs to, if it's on the shelf.
    public func pieceInHand(of node: SCNNode) -> Piece? {
        shelf.piece(for: node)
    }

    /// Crazyhouse: the shelf node showing a held piece, for dragging.
    public func handNode(for piece: Piece) -> SCNNode? {
        shelf.pieceNode(for: piece)
    }

    /// The square of a piece node, or of the piece a child node belongs to.
    public func square(of node: SCNNode) -> Square? {
        var current: SCNNode? = node
        while let candidate = current {
            if let pieceNode = candidate as? PieceNode {
                return pieceNodes.first { $0.value === pieceNode }?.key
            }
            current = candidate.parent
        }
        return nil
    }

    /// The node showing the piece on a square, for dragging.
    public func pieceNode(at square: Square) -> SCNNode? {
        pieceNodes[square]
    }

    private func slide(_ piece: Piece, from: Square, to: Square, duration: TimeInterval) -> SCNAction {
        let start = BoardLayout.center(of: from)
        let end = BoardLayout.center(of: to)
        if piece.kind == .knight {
            let hop = SCNAction.customAction(duration: duration) { node, elapsed in
                let t = Float(elapsed / duration)
                let point = start + (end - start) * t
                node.position = SCNVector3(point.x, 8 * t * (1 - t), point.z)
            }
            return hop
        }
        let move = SCNAction.move(to: SCNVector3(end), duration: duration)
        move.timingMode = .easeInEaseOut
        return move
    }

    private func makePieceNode(_ piece: Piece) -> PieceNode {
        let node = PieceNode(piece: piece)
        let mesh = SCNNode(geometry: geometry(for: piece))
        mesh.categoryBitMask = Category.piece
        mesh.castsShadow = true
        if BoardLayout.isTurnedAround(piece) {
            mesh.eulerAngles.y = .pi
        }
        node.addChildNode(mesh)

        let shadow = SCNNode(geometry: shadowGeometry(for: piece.kind))
        let radius = SceneFloat(BoardLayout.shadowRadius(for: piece.kind))
        shadow.scale = SCNVector3(radius, radius, 1)
        shadow.eulerAngles.x = -.pi / 2
        shadow.position.y = 0.05
        shadow.castsShadow = false
        shadow.renderingOrder = 1
        node.addChildNode(shadow)
        return node
    }

    private func geometry(for piece: Piece) -> SCNGeometry? {
        if let geometry = pieceGeometries[piece] {
            return geometry
        }
        guard let shared = try? MeshLibrary.shared.geometry(for: piece.kind),
              let geometry = shared.copy() as? SCNGeometry else {
            return nil
        }
        geometry.materials = [Materials.piece(piece.kind, color: piece.color, style: pieceStyle)]
        pieceGeometries[piece] = geometry
        return geometry
    }

    private func shadowGeometry(for kind: PieceKind) -> SCNGeometry? {
        if let geometry = shadowGeometries[kind] {
            return geometry
        }
        guard let shared = try? MeshLibrary.shared.shadowDiskGeometry(),
              let geometry = shared.copy() as? SCNGeometry else {
            return nil
        }
        geometry.materials = [Materials.contactShadow()]
        shadowGeometries[kind] = geometry
        return geometry
    }

    // MARK: Scene

    private func buildScene() throws {
        let root = scene.rootNode
        scene.background.contents = PlatformColor.sRGB(white: 0.12)
        scene.lightingEnvironment.contents = ChessResources.url("irradiance.png")
        scene.lightingEnvironment.intensity = 1

        guard let board = try MeshLibrary.shared.boardGeometry().copy() as? SCNGeometry else {
            throw MeshError.missingNode(file: "board", node: "Board")
        }
        board.materials = [Materials.board(style: style)]
        boardNode.geometry = board
        boardNode.categoryBitMask = Category.board
        boardNode.castsShadow = false
        root.addChildNode(boardNode)

        let ground = SCNNode(geometry: SCNPlane(width: 400, height: 400))
        ground.geometry?.materials = [Materials.ground()]
        ground.eulerAngles.x = -.pi / 2
        ground.position.y = -SceneFloat(BoardLayout.boardHeight)
        ground.castsShadow = false
        root.addChildNode(ground)

        // The floor texture fades to white at its edges. A plain white floor beyond it reaches
        // the horizon, so a tall view, which sees farther, never sees past the floor's edge.
        let farFloor = SCNNode(geometry: SCNPlane(width: 1600, height: 1600))
        farFloor.geometry?.materials = [Materials.farFloor()]
        farFloor.eulerAngles.x = -.pi / 2
        farFloor.position.y = -SceneFloat(BoardLayout.boardHeight) - 0.05
        farFloor.castsShadow = false
        root.addChildNode(farFloor)

        root.addChildNode(piecesNode)
        root.addChildNode(shelf.node)
        root.addChildNode(overlaysNode)
        root.addChildNode(notationNode)
        root.addChildNode(camera.node)
        addLights(to: root)
        buildNotation()
    }

    /// Chess's lights (MBCMetalRenderer.mm): a main light up and to the left that casts the
    /// shadows, a spotlight straight above, and two low fill lights.
    private func addLights(to root: SCNNode) {
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1600
        key.castsShadow = true
        key.shadowMode = .forward
        key.shadowSampleCount = 16
        key.shadowRadius = 4
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.shadowColor = PlatformColor.sRGB(white: 0, alpha: 0.45)
        key.orthographicScale = 70
        key.zNear = 1
        key.zFar = 500
        key.automaticallyAdjustsShadowProjection = false
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.position = SCNVector3(-60, 200, 0)
        keyNode.look(at: SCNVector3(0, 0, 0))
        root.addChildNode(keyNode)

        let spot = SCNLight()
        spot.type = .spot
        spot.intensity = 900
        spot.spotInnerAngle = 36
        spot.spotOuterAngle = 76
        spot.attenuationStartDistance = 0
        spot.attenuationEndDistance = 250
        let spotNode = SCNNode()
        spotNode.light = spot
        spotNode.position = SCNVector3(0, 200, 0)
        spotNode.look(at: SCNVector3(0, 0, 0))
        root.addChildNode(spotNode)

        for position in [SCNVector3(-60, 5, 0), SCNVector3(50, 5, 60)] {
            let fill = SCNLight()
            fill.type = .omni
            fill.intensity = 120
            let fillNode = SCNNode()
            fillNode.light = fill
            fillNode.position = position
            root.addChildNode(fillNode)
        }
    }

    // MARK: Edge notation

    /// File letters along the viewer's edge of the frame and rank numbers along their left,
    /// cut from Chess's 4×4 digit grid: rows from the top are E–H, A–D, 5–8 and 1–4.
    private func buildNotation() {
        for file in 0..<8 {
            let node = label(glyph: (column: file % 4, row: file < 4 ? 1 : 0))
            node.name = "file"
            node.position.x = SceneFloat(Float(file) * BoardLayout.squareSize - 35)
            notationNode.addChildNode(node)
        }
        for rank in 0..<8 {
            let node = label(glyph: (column: rank % 4, row: rank < 4 ? 3 : 2))
            node.name = "rank"
            node.position.z = SceneFloat(35 - Float(rank) * BoardLayout.squareSize)
            notationNode.addChildNode(node)
        }
        placeNotation(faceBlack: false)
    }

    private func label(glyph: (column: Int, row: Int)) -> SCNNode {
        let plane = SCNPlane(width: 6, height: 6)
        let material = Materials.decal(ChessResources.url("MTL/Digit Grid/DigitGrid.png"), opacity: 0.8)
        material.diffuse.contentsTransform = SCNMatrix4Mult(
            SCNMatrix4MakeScale(0.25, 0.25, 1),
            SCNMatrix4MakeTranslation(SceneFloat(glyph.column) * 0.25, SceneFloat(glyph.row) * 0.25, 0)
        )
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.position.y = 0.1
        return node
    }

    /// Moves the edge labels to the edges nearest a viewer on one side and turns them to read
    /// from there.
    private func placeNotation(faceBlack: Bool) {
        let edge = SceneFloat(BoardLayout.boardRadius + BoardLayout.borderWidth / 2)
        for label in notationNode.childNodes {
            if label.name == "file" {
                label.position.z = faceBlack ? -edge : edge
            } else {
                label.position.x = faceBlack ? edge : -edge
            }
            label.eulerAngles = SCNVector3(-SceneFloat.pi / 2, faceBlack ? .pi : 0, 0)
        }
    }

    /// Puts the edge labels on the side the camera looks from.
    public func orientNotation(towards color: PieceColor) {
        let faceBlack = color == .black
        guard faceBlack != labelsFaceBlack else { return }
        labelsFaceBlack = faceBlack
        placeNotation(faceBlack: faceBlack)
    }

    // MARK: Overlays

    private func updateSelection() {
        selectionNode?.removeFromParentNode()
        selectionNode = nil
        guard let square = selectedSquare else { return }
        let kind = position[square]?.kind ?? .pawn
        let node = ring(at: square, radius: BoardLayout.selectionRadius(for: kind), color: .white, height: 0.35)
        overlaysNode.addChildNode(node)
        selectionNode = node
    }

    private func updateTargets() {
        targetNodes.forEach { $0.removeFromParentNode() }
        targetNodes = targetSquares.map { square in
            if let piece = position[square] {
                return ring(
                    at: square,
                    radius: BoardLayout.selectionRadius(for: piece.kind),
                    color: PlatformColor.sRGB(1, 0.55, 0.3),
                    height: 0.3
                )
            }
            let dot = SCNNode(geometry: SCNCylinder(radius: 1.4, height: 0.05))
            dot.geometry?.materials = [Materials.decal(PlatformColor.sRGB(0.35, 0.75, 1), opacity: 0.75)]
            dot.position = SCNVector3(BoardLayout.center(of: square) + SIMD3(0, 0.3, 0))
            return dot
        }
        targetNodes.forEach { overlaysNode.addChildNode($0) }
    }

    private func updateCheck() {
        checkNode?.removeFromParentNode()
        checkNode = nil
        guard let square = checkSquare else { return }
        let node = ring(
            at: square,
            radius: BoardLayout.selectionRadius(for: .king),
            color: PlatformColor.sRGB(1, 0.15, 0.1),
            height: 0.25
        )
        overlaysNode.addChildNode(node)
        checkNode = node
    }

    private func ring(at square: Square, radius: Float, color: PlatformColor, height: Float) -> SCNNode {
        ring(at: BoardLayout.center(of: square), radius: radius, color: color, height: height)
    }

    private func ring(at center: SIMD3<Float>, radius: Float, color: PlatformColor, height: Float) -> SCNNode {
        let size = CGFloat(radius * 2)
        let plane = SCNPlane(width: size, height: size)
        plane.materials = [Materials.decal(ChessResources.url("MTL/Piece Selection/PieceSelection.png"), color: color)]
        let node = SCNNode(geometry: plane)
        node.position = SCNVector3(center + SIMD3(0, height, 0))
        node.eulerAngles.x = -.pi / 2
        return node
    }

    private func updateLastMoveArrow() {
        lastMoveNode?.removeFromParentNode()
        lastMoveNode = nil
        guard let move = lastMove, let from = move.from else { return }
        let moverIsWhite = position[move.to]?.color != .black
        let color = moverIsWhite
            ? PlatformColor.sRGB(white: 0.95)
            : PlatformColor.sRGB(white: 0.08)
        let node = arrow(from: from, to: move.to, color: color, opacity: 0.55, height: 0.15)
        overlaysNode.addChildNode(node)
        lastMoveNode = node
    }

    private func updateHintArrow() {
        hintNode?.removeFromParentNode()
        hintNode = nil
        guard let move = hintMove, let from = move.from else { return }
        let node = arrow(
            from: from,
            to: move.to,
            color: PlatformColor.sRGB(0.3, 0.65, 1),
            opacity: 0.85,
            height: 0.2
        )
        let pulse = SCNAction.sequence([.fadeOpacity(to: 0.35, duration: 0.6), .fadeOpacity(to: 0.85, duration: 0.6)])
        node.runAction(.repeatForever(pulse))
        overlaysNode.addChildNode(node)
        hintNode = node
    }

    /// A flat arrow lying on the board from one square's center toward another's.
    private func arrow(from: Square, to: Square, color: PlatformColor, opacity: CGFloat, height: Float) -> SCNNode {
        let start = BoardLayout.center(of: from)
        let end = BoardLayout.center(of: to)
        let delta = end - start
        let length = CGFloat((delta.x * delta.x + delta.z * delta.z).squareRoot())
        let shaft: CGFloat = 1.3
        let headWidth: CGFloat = 3.6
        let headLength: CGFloat = 4.5
        let tip = max(length - 2, headLength + 1)

        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: -shaft, y: 1.5),
            CGPoint(x: -shaft, y: tip - headLength),
            CGPoint(x: -headWidth, y: tip - headLength),
            CGPoint(x: 0, y: tip),
            CGPoint(x: headWidth, y: tip - headLength),
            CGPoint(x: shaft, y: tip - headLength),
            CGPoint(x: shaft, y: 1.5),
        ])
        path.closeSubpath()

        let shape = SCNShape(path: scenePath(path), extrusionDepth: 0.05)
        shape.materials = [Materials.decal(color, opacity: opacity)]
        let arrow = SCNNode(geometry: shape)
        // Lay the shape flat: its +y now points to −z. Then turn it toward the target square.
        arrow.eulerAngles.x = -.pi / 2
        let holder = SCNNode()
        holder.addChildNode(arrow)
        holder.position = SCNVector3(start + SIMD3(0, height, 0))
        holder.eulerAngles.y = SceneFloat(atan2(-delta.x, -delta.z))
        return holder
    }
}

/// A piece on the board, remembering which piece it shows.
final class PieceNode: SCNNode {

    let piece: Piece

    init(piece: Piece) {
        self.piece = piece
        super.init()
        name = piece.description
    }

    required init?(coder: NSCoder) {
        nil
    }
}

#endif

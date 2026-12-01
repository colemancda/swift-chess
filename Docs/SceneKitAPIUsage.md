# SceneKit APIs used by ChessBoard3D

`ChessBoard3D` is the only module that uses SceneKit. This list is every SceneKit, ModelIO and AppKit graphics API it calls, so the Linux port (Part B of [PLAN.md](../PLAN.md)) knows what [swift-scene](https://github.com/PureSwift/swift-scene) must provide. Keep it up to date when the board code changes.

## Scene and nodes

| API | Used for |
|---|---|
| `SCNScene()`, `rootNode` | The board scene |
| `SCNScene.background.contents` (a color) | Backdrop |
| `SCNScene.lightingEnvironment.contents`, `.intensity` | Image-based lighting from `irradiance.png`, a 64×384 vertical cube-map strip |
| `SCNNode()`, `SCNNode(geometry:)`, subclassing `SCNNode` | Board, pieces, overlays, labels, lights, camera |
| `addChildNode`, `removeFromParentNode`, `childNodes`, `parent`, `name` | Scene structure; finding a piece from a hit node |
| `position`, `eulerAngles`, `scale`, `opacity` | Placement and fades |
| `categoryBitMask` | Restricting hit tests to pieces |
| `castsShadow`, `renderingOrder` | Shadow casting; drawing contact shadows after the board |
| `isHidden` | Hiding edge notation |
| `look(at:up:localFront:)` | Aiming the camera and lights |

## Actions

| API | Used for |
|---|---|
| `runAction(_:completionHandler:)`, `runAction(_:forKey:)`, `removeAction(forKey:)`, `removeAllActions()` | Move animations, the hint pulse, turning the camera |
| `SCNAction.move(to:duration:)` with `timingMode = .easeInEaseOut` | Sliding pieces |
| `SCNAction.customAction(duration:action:)` | A knight's hop; turning the camera. The block runs on SceneKit's render thread |
| `SCNAction.fadeIn`, `.fadeOut`, `.fadeOpacity(to:duration:)` | Captures, drops, the hint pulse |
| `SCNAction.wait`, `.sequence`, `.repeatForever`, `.removeFromParentNode` | Composing those |

`animate(_:)` waits for the duration itself, not for action completion, because actions only advance while a view renders the scene.

## Geometry

| API | Used for |
|---|---|
| `MDLAsset(url:)`, `count`, `object(at:)`, `MDLObject.children.objects`, `MDLMesh.name` | Reading Chess's `.usdc` meshes |
| `SCNGeometry(mdlMesh:)` (SceneKit.ModelIO) | Turning them into triangle geometry. SceneKit's own USD import keeps `.polygon` elements, which hit testing skips |
| `SCNGeometry.copy()`, `materials`, `boundingBox`, `sources(for:)`, `elements`, `SCNGeometryElement.primitiveType` | One geometry per piece and color sharing vertex data; tests |
| `SCNPlane(width:height:)` | Ground, selection rings, labels |
| `SCNCylinder(radius:height:)` | Target dots |
| `SCNShape(path:extrusionDepth:)` with an `NSBezierPath` | Flat move arrows |

## Materials

| API | Used for |
|---|---|
| `lightingModel = .physicallyBased` / `.constant` | Board and pieces / ground and overlays |
| `diffuse.contents` (file URL, `NSImage`, `NSColor`), `diffuse.intensity` | Base color from Chess's textures and style values |
| `normal.contents` | Per-piece normal maps |
| `roughness.contents`, `.textureComponents = .red`, `.intensity` | Roughness from the red channel of `R_AO`, scaled by 0.8 |
| `ambientOcclusion.contents`, `.textureComponents = .green` | Occlusion from the green channel of `R_AO` |
| `metalness.contents` (a number) | Style metalness |
| `multiply.contents` | Tinting decals |
| `diffuse.contentsTransform` (`SCNMatrix4MakeScale`, `SCNMatrix4MakeTranslation`, `SCNMatrix4Mult`), `wrapS`/`wrapT = .clamp` | Cutting one glyph out of the 4×4 digit atlas |
| `transparency`, `blendMode = .alpha`, `isDoubleSided`, `writesToDepthBuffer` | Decals lying on the board |

## Lights and camera

| API | Used for |
|---|---|
| `SCNLight` `.directional`, `.spot`, `.omni`; `intensity` | Chess's main light, overhead spot and two fills |
| `castsShadow`, `shadowMode = .forward`, `shadowSampleCount`, `shadowRadius`, `shadowMapSize`, `shadowColor`, `orthographicScale`, `zNear`, `zFar`, `automaticallyAdjustsShadowProjection` | Soft shadows from the main light |
| `spotInnerAngle`, `spotOuterAngle`, `attenuationStartDistance`, `attenuationEndDistance` | The spotlight's cone |
| `SCNCamera` `fieldOfView`, `projectionDirection = .vertical`, `zNear`, `zFar`, `wantsHDR`, `wantsExposureAdaptation` | Chess's 35° camera |

## View and picking

| API | Used for |
|---|---|
| `SCNView` subclass: `scene`, `pointOfView`, `antialiasingMode`, `backgroundColor`, `allowsCameraControl`, `rendersContinuously`, `isPlaying` | The board view |
| `mouseDown`/`Dragged`/`Up`, `rightMouse…`, `scrollWheel`, `magnify` (AppKit `NSResponder`) | Clicks, drags, orbit, zoom |
| `hitTest(_:options:)` with `.categoryBitMask`, `.searchMode = .closest`, `.ignoreHiddenNodes` | Picking pieces |
| `projectPoint`, `unprojectPoint` | Ray-plane picking of squares and dragging; tests |
| `NSViewRepresentable` (SwiftUI) | Embedding the view |
| `SCNRenderer(device:options:)`, `snapshot(atTime:with:antialiasingMode:)` | Offscreen snapshots in tests only |

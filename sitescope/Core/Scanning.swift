import Foundation
import simd

/// A detected plane boundary, not a classified furniture model or proof of room coverage.
public struct SurfacePatch: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var pose: Pose
    public var vertices: [Point3]
    public var vertical: Bool
    /// A horizontal surface overhead (ARKit's ceiling classification, or well above eye height). Nil in scans saved
    /// before this was recorded, which reads as "not a ceiling".
    public var ceiling: Bool?
    public init(id: UUID, pose: Pose, vertices: [Point3], vertical: Bool, ceiling: Bool = false) {
        self.id = id
        self.pose = pose
        self.vertices = vertices
        self.vertical = vertical
        self.ceiling = ceiling ? true : nil
    }
    public var isCeiling: Bool { ceiling == true }
    public func validate() throws {
        guard vertices.count >= 3, vertices.count <= 2048,
            vertices.allSatisfy({ [$0.x, $0.y, $0.z].allSatisfy(\.isFinite) })
        else { throw SpatialError.invalidGeometry }
    }
    public var worldVertices: [SIMD3<Float>] { vertices.map { (pose.matrix * SIMD4($0.vector, 1)).xyz } }
}

/// What the scan has found of the room itself: the floor, and walls all around. Rooms have any number of walls, so
/// walls are checked by how much of the view around the room they close: twelve 30-degree sectors seen from where
/// the scan started, each closed by a wall that was swept high enough. Doors, windows and furniture leave gaps,
/// so three quarters is enough. What is missing becomes the `target` the guide points at.
public struct ScanChecklist: Equatable, Sendable {
    public static let sectors = 12
    /// Share of the sectors that must be closed by walls.
    public static let requiredWallCoverage = 0.75
    /// A wall closes its sectors once seen this high (swept from low to high) and wide (m).
    public static let wallHeight: Float = 1.2
    public static let wallWidth: Float = 0.4
    /// Floor (at floor height) or ceiling that must be seen (m²). Either one is enough: a bed can hide the floor.
    public static let floorArea: Float = 2

    /// How much of the floor is captured, 0 to 1.
    public var floorProgress: Double = 0
    /// How much of the ceiling is captured, 0 to 1.
    public var ceilingProgress: Double = 0
    /// Swept walls end at the same height: the wall-ceiling edge was seen, which fixes the ceiling.
    public var ceilingFromWalls = false
    /// Floor or ceiling, whichever is further; the edge where walls meet the ceiling counts as a full ceiling.
    public var levelProgress: Double { ceilingFromWalls ? 1 : max(floorProgress, ceilingProgress) }
    /// Share of the twelve sectors closed by walls, 0 to 1.
    public var wallCoverage: Double = 0
    /// Where to look next for the walls: a wall seen but not swept high enough, else the middle of the largest
    /// gap, 2 m out. Nil once the walls are complete.
    public var target: Target?

    public struct Target: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case sweepUp, findWall }
        public var kind: Kind
        public var point: SIMD3<Float>
    }

    /// The floor or the ceiling is captured: the room's height reference.
    public var floor: Bool { levelProgress >= 1 }
    public var wallsComplete: Bool { wallCoverage >= Self.requiredWallCoverage }
    public var complete: Bool { floor && wallsComplete }

    public init() {}
    /// `center` is where the scan started (x, y, z); the sectors are counted around it.
    public init(surfaces: [SurfacePatch], center: SIMD3<Float>) {
        floorProgress = min(1, Double(RoomShell.floorArea(surfaces) / Self.floorArea))
        ceilingProgress = min(1, Double(RoomShell.ceilingArea(surfaces) / Self.floorArea))
        ceilingFromWalls = RoomShell.edgeHeight(surfaces, top: true) != nil
        let segments = RoomShell.wallSegments(surfaces)
        let plan = SIMD2(center.x, center.z)
        var closed = Array(repeating: false, count: Self.sectors)
        var partial: [(segment: RoomShell.WallSegment, sector: Int)] = []
        for segment in segments where segment.width >= Self.wallWidth {
            let swept = segment.height >= Self.wallHeight
            let steps = max(1, Int(segment.width / 0.05))
            for step in 0...steps {
                let point = segment.start + (segment.end - segment.start) * Float(step) / Float(steps)
                let sector = Self.sector(of: point - plan)
                if swept { closed[sector] = true } else { partial.append((segment, sector)) }
            }
        }
        wallCoverage = Double(closed.filter { $0 }.count) / Double(Self.sectors)
        guard !wallsComplete else { return }
        // A wall already found but not swept high enough is the quickest fix.
        if let open = partial.first(where: { !closed[$0.sector] }) {
            target = Target(kind: .sweepUp, point: open.segment.middle)
            return
        }
        // Otherwise the middle of the largest run of open sectors (they wrap around).
        var best: (start: Int, length: Int)?
        for start in 0..<Self.sectors where !closed[start] && closed[(start + Self.sectors - 1) % Self.sectors] {
            var length = 0
            while length < Self.sectors && !closed[(start + length) % Self.sectors] { length += 1 }
            if best.map({ length > $0.length }) ?? true { best = (start, length) }
        }
        let run = best ?? (0, Self.sectors)
        let middle = (Float(run.start) + Float(run.length) / 2) * 2 * .pi / Float(Self.sectors) - .pi
        target = Target(
            kind: .findWall, point: SIMD3(center.x + 2 * sin(middle), center.y, center.z + 2 * cos(middle)))
    }

    /// The sector of a horizontal direction, with yaw = atan2(x, z) as everywhere in scanning.
    static func sector(of direction: SIMD2<Float>) -> Int {
        let yaw = atan2(direction.x, direction.y)
        return min(Self.sectors - 1, max(0, Int((yaw + .pi) / (2 * .pi) * Float(Self.sectors))))
    }
}

/// The one thing to do next while scanning, in the order a good scan needs them.
public enum ScanStep: Equatable, Sendable {
    case startMoving, findDetail, floor
    case walls
    case positions(visited: Int)
    case directions, holdStill, mapping
    case ready
}

/// The steps of a scan, gone through by the user in this order: floor or ceiling, the walls, a few spots, every
/// direction, then connecting the views. The user moves on with Next, also before a step's check is met (a window
/// can't be scanned); the checks only advise.
public enum ScanStage: Int, CaseIterable, Comparable, Sendable {
    case level, walls, spots, views, connect
    public var next: ScanStage? { ScanStage(rawValue: rawValue + 1) }
    public var previous: ScanStage? { ScanStage(rawValue: rawValue - 1) }
    public static func < (a: ScanStage, b: ScanStage) -> Bool { a.rawValue < b.rawValue }
}

/// Observable ARKit evidence, deliberately not a percentage of the physical room scanned.
public struct ScanProgress: Equatable, Sendable {
    /// A per-frame observation heuristic, not confidence in the complete room map.
    public static let minimumFeatureCount = 20
    public var normalTracking = false
    public var mapReady = false
    public var stableSeconds: Double = 0
    public var featureCount = 0
    public var surfaces: [SurfacePatch] = []
    public var coverage = ScanCoverage()
    public var cameraYaw: Float = 0
    public var observedSurfaceCount = 0
    public var renderingReduced = false
    /// Floor and walls found among all surfaces detected so far (not only the ones drawn).
    public var checklist = ScanChecklist()
    /// The turn from where the camera looks to the checklist's target (radians, positive = left), rounded to 5°.
    public var targetTurn: Float?
    /// ARKit's best mapping state (`.mapped`), which recognition needs; `mapReady` also accepts `.extending`.
    public var mapComplete = false
    public init() {}
    public var verticalCount: Int { surfaces.filter(\.vertical).count }
    public var horizontalCount: Int { surfaces.count - verticalCount }
    public var hasUsefulFeatures: Bool { featureCount >= Self.minimumFeatureCount }
    /// How much trackable detail the camera sees now, 0 to 4, like signal bars. Recognizing a room needs the same
    /// kind of detail the scan saved, so this is shown while searching. Quantized so the UI only updates on a change.
    public var detailLevel = 0
    public static func detailLevel(featureCount: Int) -> Int {
        [20, 60, 120, 250].filter { featureCount >= $0 }.count
    }
    /// Readiness gates: all must hold, so a room is never finished on a single signal.
    /// The 2 s stability window keeps a briefly good frame from ending the scan.
    public var canFinish: Bool {
        normalTracking && mapReady && mapComplete && hasUsefulFeatures && stableSeconds >= 2 && !surfaces.isEmpty
            && coverage.ready && checklist.complete
    }
    /// What saving needs at the least, whatever the checks say: normal tracking, a room map and a surface.
    public var canSave: Bool { normalTracking && mapReady && !surfaces.isEmpty }

    /// Whether a stage's check is met.
    public func isDone(_ stage: ScanStage) -> Bool {
        switch stage {
        case .level: return checklist.floor
        case .walls: return checklist.wallsComplete
        case .spots: return coverage.positions.count >= 3
        case .views: return coverage.headings.count >= 4
        case .connect: return mapComplete && hasUsefulFeatures
        }
    }
    /// How far a stage is, 0 to 1.
    public func progress(of stage: ScanStage) -> Double {
        switch stage {
        case .level: return checklist.levelProgress
        case .walls: return min(1, checklist.wallCoverage / ScanChecklist.requiredWallCoverage)
        case .spots: return min(1, Double(coverage.positions.count) / 3)
        case .views:
            // Recorded directions plus the one being held.
            let pending =
                coverage.directionProgress.enumerated().filter { !coverage.headings.contains($0.offset) }
                .map(\.element).max() ?? 0
            return min(1, (Double(coverage.headings.count) + pending) / 4)
        case .connect: return (mapComplete ? 0.5 : mapReady ? 0.25 : 0) + (hasUsefulFeatures ? 0.5 : 0)
        }
    }

    /// How far the current step's subject is, 0 to 1, or nil when the step has no measure. The guide stays on a
    /// subject until this is full.
    public var stepProgress: Double? {
        switch nextStep {
        case .floor: return checklist.levelProgress
        case .walls: return min(1, checklist.wallCoverage / ScanChecklist.requiredWallCoverage)
        case .directions:
            return coverage.directionProgress.enumerated().filter { !coverage.headings.contains($0.offset) }
                .map(\.element).max()
        default: return nil
        }
    }
    /// The next thing to do, always one: the first unmet requirement in scanning order.
    public var nextStep: ScanStep {
        if !normalTracking { return .startMoving }
        // Flat walls and floors have few feature points, yet they are what the scan captures; ARKit reports real
        // tracking trouble itself. Detail matters for the saved map, so it is asked for last, before finishing.
        // Walls first: they can be swept from the floor or from the ceiling. Then floor or ceiling, whichever is free.
        if !checklist.wallsComplete { return .walls }
        if !checklist.floor { return .floor }
        if coverage.positions.count < 3 { return .positions(visited: coverage.positions.count) }
        if coverage.headings.count < 4 { return .directions }
        if !mapReady || !mapComplete { return .mapping }
        if !hasUsefulFeatures { return .findDetail }
        if stableSeconds < 2 { return .holdStill }
        return canFinish ? .ready : .holdStill
    }
    /// Coarse progress step for the UI (0 to 3); each step needs the previous one's evidence.
    public var stage: Int {
        guard normalTracking else { return 0 }
        if canFinish { return 3 }
        if !surfaces.isEmpty { return 2 }
        return normalTracking ? 1 : 0
    }
}

/// Movement evidence for a multi-view scan; not a guarantee of geometric or recognition coverage.
public struct ScanCoverage: Equatable, Sendable {
    public private(set) var headings: Set<Int> = []
    public private(set) var positions: [Point3] = []
    public private(set) var currentHeading: Int?
    private var previousTime: TimeInterval?
    private var pendingHeading: Int?
    private var pendingPosition: SIMD3<Float>?
    private var pendingStart: TimeInterval?
    private var pendingElapsed: TimeInterval = 0
    private var pendingRecorded = false
    /// How long the camera must hold still facing one direction before that view counts. Long enough that ARKit
    /// collects the details of that view, not just a glance.
    public let dwell: TimeInterval

    public init(dwell: TimeInterval = 1.5) { self.dwell = dwell }
    /// Four headings and three well-separated positions are the minimum for a multi-view scan.
    public var ready: Bool { headings.count >= 4 && positions.count >= 3 }
    /// Per-direction progress (0 to 1) for the four 90-degree headings, used to fill the four direction bars.
    public var directionProgress: [Double] {
        (0..<4).map { heading in
            if headings.contains(heading) { return 1 }
            guard pendingHeading == heading else { return 0 }
            return min(1, max(0, pendingElapsed / dwell))
        }
    }

    /// The signed turn (radians, positive = to the left) from a camera yaw to the middle of the nearest direction
    /// not recorded yet, or nil once all four are. Yaw is `atan2(forward.x, forward.z)`, as in `observe`, so the
    /// four directions are the 90-degree sectors starting at -π.
    public func turnToMissingDirection(fromYaw yaw: Float) -> Float? {
        guard yaw.isFinite else { return nil }
        let quarter = Float.pi / 2
        return (0..<4).filter { !headings.contains($0) }
            .map { heading -> Float in
                let centre = (Float(heading) + 0.5) * quarter - .pi
                var turn = (centre - yaw).truncatingRemainder(dividingBy: 2 * .pi)
                if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
                return turn
            }
            .min { abs($0) < abs($1) }
    }

    /// Only a continuous reliable pause qualifies a view. Tracking loss preserves completed views.
    /// A forward vector under 0.3 m horizontal length (camera pointing near up or down) has no usable heading.
    public mutating func observe(position: SIMD3<Float>, forward: SIMD3<Float>, reliable: Bool, at time: TimeInterval) {
        guard time.isFinite, reliable,
            [position.x, position.y, position.z, forward.x, forward.y, forward.z].allSatisfy(\.isFinite),
            hypot(Double(forward.x), Double(forward.z)) > 0.3
        else {
            resetPending()
            currentHeading = nil
            previousTime = time.isFinite ? time : nil
            return
        }
        let angle = atan2(Double(forward.x), Double(forward.z)) + Double.pi
        let heading = max(0, min(3, Int(angle / (Double.pi / 2))))
        currentHeading = heading
        let continuous = previousTime.map { time >= $0 && time - $0 <= 1 } ?? false
        previousTime = time
        let stationary =
            pendingPosition.map {
                hypot(Double(position.x) - Double($0.x), Double(position.z) - Double($0.z)) <= 0.35
            } ?? false
        guard continuous, pendingHeading == heading, stationary, let start = pendingStart else {
            // A finite out-of-order sample starts a fresh candidate at its own timestamp.
            pendingHeading = heading
            pendingPosition = position
            pendingStart = time
            pendingElapsed = 0
            pendingRecorded = false
            return
        }
        pendingElapsed = min(dwell, max(0, time - start))
        guard pendingElapsed >= dwell, !pendingRecorded else { return }
        headings.insert(heading)
        let horizontal = SIMD2(position.x, position.z)
        if positions.count < 32
            && positions.allSatisfy({
                hypot(Double($0.x) - Double(horizontal.x), Double($0.z) - Double(horizontal.y)) >= 0.5
            })
        {
            positions.append(Point3(position))
            pendingRecorded = true
        }
    }

    private mutating func resetPending() {
        pendingHeading = nil
        pendingPosition = nil
        pendingStart = nil
        pendingElapsed = 0
        pendingRecorded = false
    }

    /// Discards only the in-progress view when tracking or observation is interrupted.
    public mutating func interrupt() {
        resetPending()
        previousTime = nil
        currentHeading = nil
    }

    public var instruction: String {
        if positions.count < 3 {
            return "Walk to three positions at least 0.5 m apart. Pause at each to capture textured details."
        }
        if headings.count < 4 { return "Turn toward each remaining direction and pause to capture a steady view." }
        return "Look back at captured details as you return, so the room map connects."
    }
}

//
//  MovementScreen.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 11/12/26.
//
//  Scored movement tests: squat, single-leg squat and lunge. Each test counts a few reps and scores
//  them 0–100 from depth, knee alignment, pelvis and trunk control. Pure value types: no camera, no UI.
//  The thresholds are provisional until a physio validates them.
//

import CoreGraphics
import Foundation

/// The tests of a movement screen. Raw values are stored in `outcome_scores.answers`: never renamed.
public enum MovementTestKind: String, Sendable, Codable, CaseIterable {
    /// Both legs, facing the camera.
    case squat
    /// One leg, facing the camera. Done on each leg.
    case singleLegSquat
    /// One leg forward, side to the camera. Done with each leg forward.
    case lunge

    /// How the patient stands to the camera.
    public var view: ScreenView { self == .lunge ? .side : .front }
    /// Done once per leg (`MovementTest.side` is the working leg).
    public var isPerSide: Bool { self != .squat }
}

/// How the patient stands to the camera.
public enum ScreenView: String, Sendable, Codable {
    case front, side
}

/// One rep's worst moment. Angles in degrees.
public struct ScreenRep: Sendable, Equatable, Codable {
    /// Squats: how far the hips went down, as a share of the leg's length (0.4 ≈ thighs near parallel).
    /// Lunge: the front knee's flexion, in degrees.
    public let depth: Double
    /// Knee moving toward the midline (frontal plane projection angle), the worse knee. Front view only.
    /// + = inward (valgus). nil in the lunge.
    public let kneeValgus: Double?
    /// Hip line tilt from the standing posture. Front view only; nil in the lunge.
    public let pelvicDrop: Double?
    /// Trunk away from its standing posture: sideways in the front view, forward in the side view.
    public let trunkLean: Double
    public let duration: TimeInterval

    public init(depth: Double, kneeValgus: Double?, pelvicDrop: Double?, trunkLean: Double, duration: TimeInterval) {
        self.depth = depth
        self.kneeValgus = kneeValgus
        self.pelvicDrop = pelvicDrop
        self.trunkLean = trunkLean
        self.duration = duration
    }
}

/// A test's score, 0–100 each. `pelvis` and `alignment` are nil where the view can't see them.
public struct ScreenScore: Sendable, Equatable, Codable {
    public let depth: Int
    public let alignment: Int?
    public let pelvis: Int?
    public let trunk: Int
    /// Weighted mean of the parts: depth 30%, alignment 30%, pelvis 20%, trunk 20% (re-weighted
    /// over the parts there are).
    public let total: Int
}

/// One finished test.
public struct MovementTestResult: Sendable, Equatable, Codable {
    public let kind: MovementTestKind
    /// The working leg for single-leg tests; nil for the squat.
    public let side: BodySide?
    public let reps: [ScreenRep]
    public let score: ScreenScore
}

/// How to score. Every value is provisional until validated with a physio.
public enum MovementScoring {
    /// (full marks, zero) for each measure. Between them the score falls linearly.
    public static func depthRange(_ kind: MovementTestKind) -> (full: Double, zero: Double) {
        switch kind {
        case .squat: (0.40, 0.10)
        case .singleLegSquat: (0.25, 0.05)
        case .lunge: (90, 30)
        }
    }
    public static let valgusRange = (full: 5.0, zero: 20.0)
    public static let pelvicDropRange = (full: 3.0, zero: 12.0)
    public static func trunkRange(_ kind: MovementTestKind) -> (full: Double, zero: Double) {
        kind.view == .side ? (15, 40) : (5, 20)
    }

    /// 100 at or past `full`, 0 at or past `zero`, linear between. Works both ways (more is better
    /// for depth, less is better for the rest).
    static func points(_ value: Double, full: Double, zero: Double) -> Double {
        guard full != zero else { return value >= full ? 100 : 0 }
        return min(max((value - zero) / (full - zero), 0), 1) * 100
    }

    public static func score(_ kind: MovementTestKind, reps: [ScreenRep]) -> ScreenScore {
        guard !reps.isEmpty else { return ScreenScore(depth: 0, alignment: nil, pelvis: nil, trunk: 0, total: 0) }
        func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }

        let d = depthRange(kind)
        let depth = mean(reps.map { points($0.depth, full: d.full, zero: d.zero) }) ?? 0
        let alignment = mean(reps.compactMap { $0.kneeValgus }.map { points(max($0, 0), full: valgusRange.full, zero: valgusRange.zero) })
        let pelvis = mean(reps.compactMap { $0.pelvicDrop }.map { points(abs($0), full: pelvicDropRange.full, zero: pelvicDropRange.zero) })
        let t = trunkRange(kind)
        let trunk = mean(reps.map { points(abs($0.trunkLean), full: t.full, zero: t.zero) }) ?? 0

        var weighted = depth * 0.3 + trunk * 0.2
        var weights = 0.5
        if let alignment { weighted += alignment * 0.3; weights += 0.3 }
        if let pelvis { weighted += pelvis * 0.2; weights += 0.2 }
        return ScreenScore(depth: Int(depth.rounded()), alignment: alignment.map { Int($0.rounded()) },
                           pelvis: pelvis.map { Int($0.rounded()) }, trunk: Int(trunk.rounded()),
                           total: Int((weighted / weights).rounded()))
    }

    /// The screen's score: the mean of the tests, each single-leg test as the mean of its two sides.
    /// nil without results.
    public static func overall(_ results: [MovementTestResult]) -> Int? {
        let byKind = Dictionary(grouping: results, by: \.kind)
        let tests = MovementTestKind.allCases.compactMap { kind -> Double? in
            guard let done = byKind[kind], !done.isEmpty else { return nil }
            return Double(done.map(\.score.total).reduce(0, +)) / Double(done.count)
        }
        guard !tests.isEmpty else { return nil }
        return Int((tests.reduce(0, +) / Double(tests.count)).rounded())
    }

    /// Points between the left and the right leg in a single-leg test (0 = alike), nil without both.
    public static func sideGap(_ results: [MovementTestResult], kind: MovementTestKind) -> Int? {
        guard let left = results.first(where: { $0.kind == kind && $0.side == .left }),
              let right = results.first(where: { $0.kind == kind && $0.side == .right }) else { return nil }
        return abs(left.score.total - right.score.total)
    }
}

/// Runs one test: learns the standing posture, counts `targetReps` reps and scores them.
///
/// Flow: feed every pose to `process(_:)`. After `restFrames` frames standing still with the needed
/// joints in view, `.ready` fires and reps start counting. A rep starts when the hips (or the front
/// knee, in the lunge) go past `startDepth` and ends when they come back under `endDepth`; it counts
/// when it went past `minimumDepth`. After `targetReps` reps the test is `.finished`.
public struct MovementTest: Sendable {
    public enum Event: Sendable, Equatable {
        /// Standing posture learned: the patient can start.
        case ready
        case repCompleted(ScreenRep, count: Int)
        case finished(MovementTestResult)
    }

    public let kind: MovementTestKind
    /// The working leg: the stance leg in the single-leg squat, the front leg in the lunge.
    public let side: BodySide?
    public var targetReps = 5
    /// Frames standing with the joints in view that make up the standing posture.
    public var restFrames = 15
    /// EMA factor for the depth signal. 1 = no smoothing.
    public var smoothing = 0.5
    /// Fastest a rep can be.
    public var minimumDuration: TimeInterval = 0.4

    public private(set) var isReady = false
    public private(set) var reps: [ScreenRep] = []
    public private(set) var isFinished = false
    /// The live depth signal (same units as `ScreenRep.depth`), nil before the standing posture.
    public private(set) var depth: Double?

    private struct Rest {
        var hipY: Double
        var legLength: Double
        var hipTilt: Double
        var trunk: Double
    }
    private var restSamples: [Rest] = []
    private var rest: Rest?
    private var inRep = false
    private var repStart: TimeInterval = 0
    private var peakDepth = 0.0
    private var worstValgus: Double?
    private var worstDrop: Double?
    private var worstLean = 0.0

    public init(kind: MovementTestKind, side: BodySide? = nil) {
        self.kind = kind
        self.side = kind.isPerSide ? (side ?? .left) : nil
    }

    /// Depth past which a rep starts, ends, and counts.
    public var startDepth: Double { kind == .lunge ? 25 : 0.06 }
    public var endDepth: Double { kind == .lunge ? 15 : 0.04 }
    public var minimumDepth: Double { kind == .lunge ? 30 : 0.08 }

    /// Joints the test needs in view.
    public var joints: [Joint] {
        if kind.view == .side, let side {
            return [.shoulder(side), .hip(side), .knee(side), .ankle(side)]
        }
        return [.leftShoulder, .rightShoulder, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
    }

    public mutating func process(_ pose: Pose) -> [Event] {
        guard !isFinished, let frame = read(pose) else { return [] }

        guard let rest else {
            restSamples.append(frame)
            guard restSamples.count >= restFrames else { return [] }
            let n = Double(restSamples.count)
            rest = Rest(hipY: restSamples.map(\.hipY).reduce(0, +) / n,
                        legLength: restSamples.map(\.legLength).reduce(0, +) / n,
                        hipTilt: restSamples.map(\.hipTilt).reduce(0, +) / n,
                        trunk: restSamples.map(\.trunk).reduce(0, +) / n)
            isReady = true
            return [.ready]
        }

        let raw: Double
        if kind == .lunge {
            guard let side, let flexion = Self.kneeFlexion(pose, side) else { return [] }
            raw = flexion
        } else {
            guard rest.legLength > 0 else { return [] }
            raw = (frame.hipY - rest.hipY) / rest.legLength
        }
        let signal = depth.map { $0 + smoothing * (raw - $0) } ?? raw
        depth = signal

        if !inRep, signal > startDepth {
            inRep = true
            repStart = pose.timestamp
            peakDepth = signal
            worstValgus = nil
            worstDrop = nil
            worstLean = 0
        }
        guard inRep else { return [] }

        peakDepth = max(peakDepth, signal)
        let lean = frame.trunk - rest.trunk
        if abs(lean) > abs(worstLean) { worstLean = lean }
        if kind.view == .front {
            let drop = frame.hipTilt - rest.hipTilt
            if abs(drop) > abs(worstDrop ?? 0) || worstDrop == nil { worstDrop = drop }
            if let valgus = Self.valgus(pose, legs: side.map { [$0] } ?? [.left, .right]) {
                worstValgus = max(worstValgus ?? valgus, valgus)
            }
        }

        guard signal < endDepth else { return [] }
        inRep = false
        let duration = pose.timestamp - repStart
        guard peakDepth >= minimumDepth, duration >= minimumDuration else { return [] }

        let rep = ScreenRep(depth: peakDepth, kneeValgus: kind.view == .front ? (worstValgus ?? 0) : nil,
                            pelvicDrop: kind.view == .front ? (worstDrop ?? 0) : nil,
                            trunkLean: worstLean, duration: duration)
        reps.append(rep)
        var events: [Event] = [.repCompleted(rep, count: reps.count)]
        if reps.count >= targetReps {
            isFinished = true
            events.append(.finished(result))
        }
        return events
    }

    /// The result so far (also to stop early).
    public var result: MovementTestResult {
        MovementTestResult(kind: kind, side: side, reps: reps, score: MovementScoring.score(kind, reps: reps))
    }

    // MARK: - Reading a frame

    private func read(_ pose: Pose) -> Rest? {
        if kind.view == .side {
            guard let side, let shoulder = pose[.shoulder(side)], let hip = pose[.hip(side)],
                  let knee = pose[.knee(side)], let ankle = pose[.ankle(side)] else { return nil }
            let trunk = Self.lean(from: hip, to: shoulder)
            return Rest(hipY: Double(hip.y), legLength: Self.distance(hip, knee) + Self.distance(knee, ankle),
                        hipTilt: 0, trunk: trunk)
        }
        guard let ls = pose[.leftShoulder], let rs = pose[.rightShoulder], let lh = pose[.leftHip], let rh = pose[.rightHip],
              let lk = pose[.leftKnee], let rk = pose[.rightKnee], let la = pose[.leftAnkle], let ra = pose[.rightAnkle] else { return nil }
        let midHip = CGPoint(x: (lh.x + rh.x) / 2, y: (lh.y + rh.y) / 2)
        let midShoulder = CGPoint(x: (ls.x + rs.x) / 2, y: (ls.y + rs.y) / 2)
        let legs = (Self.distance(lh, lk) + Self.distance(lk, la) + Self.distance(rh, rk) + Self.distance(rk, ra)) / 2
        // The single-leg squat follows the stance hip: the other one is free to drop.
        let hipY = side.map { Double($0 == .left ? lh.y : rh.y) } ?? Double(midHip.y)
        return Rest(hipY: hipY, legLength: legs, hipTilt: Self.signedTilt(lh, rh),
                    trunk: Self.lean(from: midHip, to: midShoulder))
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(a.x - b.x), Double(a.y - b.y))
    }

    /// Degrees the line from `from` up to `to` leans from vertical, signed by the direction in the image.
    static func lean(from: CGPoint, to: CGPoint) -> Double {
        let dx = Double(to.x - from.x), dy = Double(from.y - to.y)
        guard dx != 0 || dy != 0 else { return 0 }
        return atan2(dx, dy) * 180 / .pi
    }

    /// Hip line tilt in degrees, signed: + = the right hip lower in the image.
    static func signedTilt(_ left: CGPoint, _ right: CGPoint) -> Double {
        let dx = abs(Double(right.x - left.x)), dy = Double(right.y - left.y)
        guard dx > 0 || dy != 0 else { return 0 }
        return atan2(dy, dx) * 180 / .pi
    }

    static func kneeFlexion(_ pose: Pose, _ side: BodySide) -> Double? {
        guard let hip = pose[.hip(side)], let knee = pose[.knee(side)], let ankle = pose[.ankle(side)],
              let angle = Geometry.angle(at: knee, hip, ankle) else { return nil }
        return 180 - angle
    }

    /// Frontal plane projection angle of the worse knee: 180° minus the hip–knee–ankle angle, + when the
    /// knee sits toward the midline of the hip–ankle line (valgus), − when outward.
    static func valgus(_ pose: Pose, legs: [BodySide]) -> Double? {
        let values = legs.compactMap { side -> Double? in
            guard let hip = pose[.hip(side)], let knee = pose[.knee(side)], let ankle = pose[.ankle(side)],
                  let otherHip = pose[.hip(side.opposite)],
                  let angle = Geometry.angle(at: knee, hip, ankle) else { return nil }
            let span = Double(ankle.y - hip.y)
            guard span != 0 else { return nil }
            let t = Double(knee.y - hip.y) / span
            let lineX = Double(hip.x) + t * Double(ankle.x - hip.x)
            let offset = Double(knee.x) - lineX
            let medial = Double(otherHip.x - hip.x)
            let sign: Double = offset * medial > 0 ? 1 : -1
            return (180 - angle) * sign
        }
        return values.max()
    }
}

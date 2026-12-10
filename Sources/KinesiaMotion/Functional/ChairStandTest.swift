//
//  ChairStandTest.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 9/12/26.
//
//  The 30-second chair stand test (CDC STEADI): how many times the patient stands up fully from a
//  chair in 30 seconds, arms crossed. Seen from the side. Reads the thigh's angle from vertical
//  (about 90° seated, near 0° standing) and the knee, so a half stand doesn't count.
//

import Foundation

/// Counts full stands from a chair in a fixed time. Pure value type: no camera, no UI.
///
/// Flow: feed every pose to `process(_:)`. Once the patient has sat still for `settleTime`,
/// `isReady` turns true; then `start(at:)` (after the app's countdown) starts the clock. The test
/// finishes by itself after `duration`; `stop(at:)` ends it early.
public struct ChairStandTest: Sendable {
    public enum Posture: String, Sendable, Codable {
        case seated, rising, standing
    }

    public enum Phase: Sendable, Equatable {
        /// Getting into the chair; the clock hasn't started.
        case waiting
        /// Counting. `remaining` in seconds.
        case running(remaining: TimeInterval)
        case finished(ChairStandResult)
    }

    public enum Event: Sendable, Equatable {
        /// The patient sat down and stayed still: the test can start.
        case ready
        /// A full stand counted. `count` = stands so far.
        case standCompleted(count: Int)
        case finished(ChairStandResult)
    }

    /// Length of the test.
    public var duration: TimeInterval = 30
    /// Thigh from vertical at or above which the patient is seated.
    public var seatedAngle = 60.0
    /// Thigh from vertical at or below which the patient is standing.
    public var standingAngle = 25.0
    /// Knee flexion at or below which the knee is straight enough to call it standing.
    public var straightKnee = 30.0
    /// When time runs out mid-rise, the stand counts if the thigh is past this (more than halfway up).
    public var halfwayAngle = 45.0
    /// Seconds seated and still before the test is ready.
    public var settleTime: TimeInterval = 0.5
    /// EMA factor for the angles. 1 = no smoothing.
    public var smoothing = 0.5

    public private(set) var phase: Phase = .waiting
    public private(set) var posture: Posture?
    /// Smoothed thigh angle from vertical. nil until the hip and knee are seen.
    public private(set) var thighAngle: Double?
    /// Smoothed knee flexion. nil when the ankle isn't seen.
    public private(set) var kneeFlexion: Double?
    public private(set) var stands = 0
    /// The side the angles come from on the last frame (the one the detector sees better).
    public private(set) var side: BodySide?

    private var seatedSince: TimeInterval?
    private var announcedReady = false
    private var startTime: TimeInterval?
    private var standTimes: [TimeInterval] = []
    private var runningFrames = 0
    private var seenFrames = 0

    private static let thigh = Measure.fromVertical(from: "hip", to: "knee")
    private static let knee = Measure.flexion(a: "hip", vertex: "knee", b: "ankle")

    public init() {}

    /// Seated and still: `start(at:)` will begin the test.
    public var isReady: Bool {
        if case .waiting = phase { return announcedReady && posture == .seated }
        return false
    }

    public var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// Joints the test reads, for one side.
    public static func joints(for side: BodySide) -> [Joint] {
        (thigh.joints(for: side) + knee.joints(for: side)).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    // MARK: - Frames

    public mutating func process(_ pose: Pose) -> [Event] {
        var events: [Event] = []
        let reading = Self.read(pose)
        if isRunning { runningFrames += 1 }

        if let reading {
            side = reading.side
            thighAngle = thighAngle.map { $0 + smoothing * (reading.thigh - $0) } ?? reading.thigh
            if let knee = reading.knee {
                kneeFlexion = kneeFlexion.map { $0 + smoothing * (knee - $0) } ?? knee
            } else {
                kneeFlexion = nil
            }
            if isRunning { seenFrames += 1 }
            events += updatePosture(at: pose.timestamp)
        }

        switch phase {
        case .waiting:
            if posture == .seated, let since = seatedSince, pose.timestamp - since >= settleTime, !announcedReady {
                announcedReady = true
                events.append(.ready)
            } else if posture != .seated, announcedReady {
                announcedReady = false
            }
        case .running:
            guard let startTime else { break }
            let elapsed = pose.timestamp - startTime
            if elapsed >= duration {
                events.append(.finished(finish(at: startTime + duration)))
            } else {
                phase = .running(remaining: duration - elapsed)
            }
        case .finished:
            break
        }
        return events
    }

    /// Starts the clock. Does nothing unless the patient is ready (seated and still).
    @discardableResult
    public mutating func start(at time: TimeInterval) -> Bool {
        guard isReady else { return false }
        startTime = time
        stands = 0
        standTimes = []
        runningFrames = 0
        seenFrames = 0
        phase = .running(remaining: duration)
        return true
    }

    /// Ends the test now (the patient stopped, or the app closes). Returns the result so far.
    @discardableResult
    public mutating func stop(at time: TimeInterval) -> ChairStandResult? {
        guard isRunning, let startTime else { return nil }
        return finish(at: min(time, startTime + duration))
    }

    /// Back to waiting, for another try.
    public mutating func reset() {
        self = ChairStandTest(settings: self)
    }

    private init(settings: ChairStandTest) {
        duration = settings.duration
        seatedAngle = settings.seatedAngle
        standingAngle = settings.standingAngle
        straightKnee = settings.straightKnee
        halfwayAngle = settings.halfwayAngle
        settleTime = settings.settleTime
        smoothing = settings.smoothing
    }

    // MARK: - Posture

    private mutating func updatePosture(at time: TimeInterval) -> [Event] {
        guard let thighAngle else { return [] }
        let kneeStraight = kneeFlexion.map { $0 <= straightKnee } ?? true
        let previous = posture

        if thighAngle >= seatedAngle {
            posture = .seated
        } else if thighAngle <= standingAngle, kneeStraight {
            posture = .standing
        } else if posture == .seated || posture == nil {
            posture = .rising
        }
        // Between the thresholds, standing stays standing until the patient sits again.

        if posture == .seated {
            if previous != .seated { seatedSince = time }
        } else {
            seatedSince = nil
        }

        guard isRunning, posture == .standing, previous != .standing, let startTime else { return [] }
        stands += 1
        standTimes.append(time - startTime)
        return [.standCompleted(count: stands)]
    }

    private mutating func finish(at end: TimeInterval) -> ChairStandResult {
        // CDC: more than halfway up when time runs out counts as a stand.
        let halfStand = posture == .rising && (thighAngle ?? 90) <= halfwayAngle
        let result = ChairStandResult(
            stands: stands + (halfStand ? 1 : 0),
            standTimes: standTimes,
            countedHalfStand: halfStand,
            duration: end - (startTime ?? end),
            trackedShare: runningFrames > 0 ? Double(seenFrames) / Double(runningFrames) : 0
        )
        stands = result.stands
        phase = .finished(result)
        return result
    }

    // MARK: - Reading the pose

    private struct Reading {
        let side: BodySide
        let thigh: Double
        let knee: Double?
    }

    /// The thigh (and knee) of the side the detector sees better. In a side view the far leg is
    /// hidden behind the near one and comes with lower confidence.
    private static func read(_ pose: Pose) -> Reading? {
        let readings: [(reading: Reading, confidence: Double)] = BodySide.allCases.compactMap { side in
            guard let thigh = thigh.value(in: pose, side: side, space: .image) else { return nil }
            let reading = Reading(side: side, thigh: thigh, knee: knee.value(in: pose, side: side, space: .image))
            let confidence = pose.confidence(of: [Joint.hip(side), Joint.knee(side)]) ?? 0
            // A side with its ankle in view is the better one when confidence ties.
            return (reading, confidence + (reading.knee == nil ? 0 : 0.001))
        }
        return readings.max { $0.confidence < $1.confidence }?.reading
    }
}

/// What a chair stand test measured.
public struct ChairStandResult: Sendable, Equatable, Codable {
    /// Full stands, plus the last one when it was more than halfway up at the end (CDC rule).
    public let stands: Int
    /// When each full stand happened, in seconds since the start.
    public let standTimes: [TimeInterval]
    /// The last stand was counted because it was more than halfway up when time ran out.
    public let countedHalfStand: Bool
    /// How long the test ran (shorter than 30 s if it was stopped).
    public let duration: TimeInterval
    /// Share of the test's frames where the hip and knee were seen, 0...1. Low = less reliable.
    public let trackedShare: Double

    public init(stands: Int, standTimes: [TimeInterval], countedHalfStand: Bool, duration: TimeInterval, trackedShare: Double) {
        self.stands = stands
        self.standTimes = standTimes
        self.countedHalfStand = countedHalfStand
        self.duration = duration
        self.trackedShare = trackedShare
    }

    /// The test ran its full time.
    public var isComplete: Bool { duration >= 29.5 }
}

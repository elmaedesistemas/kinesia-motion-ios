//
//  TimedUpAndGoTest.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 20/12/26.
//
//  The Timed Up and Go test (CDC STEADI): from "go", the patient stands up from a chair, walks 3 m at their
//  usual pace, turns, walks back and sits down. Seen from the side, like the chair stand test: the thigh's
//  angle from vertical says seated or standing. The clock stops by itself when the patient is seated again;
//  in between they may leave the image.
//

import Foundation

/// Times one Timed Up and Go. Pure value type: no camera, no UI.
///
/// Flow: feed every pose to `process(_:)`. Once the patient has sat still for `settleTime`, `isReady` turns
/// true; then `start(at:)` (on the app's "go") starts the clock. It finishes by itself when the patient sits
/// down again after being up at least `minimumUp`, or after `timeLimit`; `stop(at:)` ends it by hand.
public struct TimedUpAndGoTest: Sendable {
    public typealias Posture = ChairStandTest.Posture

    public enum Phase: Sendable, Equatable {
        /// Getting into the chair; the clock hasn't started.
        case waiting
        /// Timing. `elapsed` in seconds.
        case running(elapsed: TimeInterval)
        case finished(TimedUpAndGoResult)
    }

    public enum Event: Sendable, Equatable {
        /// The patient sat down and stayed still: the test can start.
        case ready
        /// The patient is up. `after` = seconds since "go".
        case stoodUp(after: TimeInterval)
        case finished(TimedUpAndGoResult)
    }

    /// Thigh from vertical at or above which the patient is seated.
    public var seatedAngle = 60.0
    /// Thigh from vertical at or below which the patient is standing.
    public var standingAngle = 25.0
    /// Knee flexion at or below which the knee is straight enough to call it standing.
    public var straightKnee = 30.0
    /// Seconds seated and still before the test is ready.
    public var settleTime: TimeInterval = 0.5
    /// Seconds the patient must be up before sitting ends the test, so a rise and sit back doesn't.
    public var minimumUp: TimeInterval = 2
    /// Seconds seated at the end before the test calls it done. The time stops when the sitting began.
    public var seatedHold: TimeInterval = 0.4
    /// The test ends by itself after this, unfinished.
    public var timeLimit: TimeInterval = 120
    /// EMA factor for the angles. 1 = no smoothing.
    public var smoothing = 0.5

    public private(set) var phase: Phase = .waiting
    public private(set) var posture: Posture?
    /// Smoothed thigh angle from vertical. nil until the hip and knee are seen.
    public private(set) var thighAngle: Double?
    /// Smoothed knee flexion. nil when the ankle isn't seen.
    public private(set) var kneeFlexion: Double?
    /// The side the angles come from on the last frame.
    public private(set) var side: BodySide?

    private var seatedSince: TimeInterval?
    private var announcedReady = false
    private var startTime: TimeInterval?
    private var stoodAt: TimeInterval?
    /// The last moment the patient was seen standing (walking back to the chair).
    private var lastStanding: TimeInterval?
    private var runningFrames = 0
    private var seenFrames = 0

    public init() {}

    public var isReady: Bool {
        if case .waiting = phase { return announcedReady && posture == .seated }
        return false
    }

    public var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// The patient has stood up since "go".
    public var hasStoodUp: Bool { stoodAt != nil }

    /// Joints the test reads, for one side.
    public static func joints(for side: BodySide) -> [Joint] { ChairStandTest.joints(for: side) }

    // MARK: - Frames

    public mutating func process(_ pose: Pose) -> [Event] {
        var events: [Event] = []
        let reading = SeatedReading.read(pose)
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
            if let stoodAt, let since = seatedSince, posture == .seated, since - stoodAt >= minimumUp,
               pose.timestamp - since >= seatedHold {
                events.append(.finished(finish(at: since, byHand: false)))
            } else if elapsed >= timeLimit {
                events.append(.finished(finish(at: startTime + timeLimit, byHand: false)))
            } else {
                phase = .running(elapsed: elapsed)
            }
        case .finished:
            break
        }
        return events
    }

    /// Starts the clock on "go". Does nothing unless the patient is ready (seated and still).
    @discardableResult
    public mutating func start(at time: TimeInterval) -> Bool {
        guard isReady else { return false }
        startTime = time
        stoodAt = nil
        lastStanding = nil
        runningFrames = 0
        seenFrames = 0
        phase = .running(elapsed: 0)
        return true
    }

    /// Ends the test by hand (the patient sat down out of view, or the app closes). Returns the time so far.
    @discardableResult
    public mutating func stop(at time: TimeInterval) -> TimedUpAndGoResult? {
        guard isRunning, let startTime else { return nil }
        return finish(at: min(time, startTime + timeLimit), byHand: true)
    }

    /// Back to waiting, for another try.
    public mutating func reset() {
        self = TimedUpAndGoTest(settings: self)
    }

    private init(settings: TimedUpAndGoTest) {
        seatedAngle = settings.seatedAngle
        standingAngle = settings.standingAngle
        straightKnee = settings.straightKnee
        settleTime = settings.settleTime
        minimumUp = settings.minimumUp
        seatedHold = settings.seatedHold
        timeLimit = settings.timeLimit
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

        if posture == .seated {
            if previous != .seated { seatedSince = time }
        } else {
            seatedSince = nil
        }

        guard isRunning, let startTime else { return [] }
        if posture == .standing { lastStanding = time }
        guard posture == .standing, stoodAt == nil else { return [] }
        stoodAt = time
        return [.stoodUp(after: time - startTime)]
    }

    private mutating func finish(at end: TimeInterval, byHand: Bool) -> TimedUpAndGoResult {
        let start = startTime ?? end
        let sat = !byHand && stoodAt != nil && posture == .seated
        let result = TimedUpAndGoResult(
            seconds: end - start,
            riseSeconds: stoodAt.map { $0 - start },
            sitSeconds: sat ? lastStanding.map { max(0, end - $0) } : nil,
            endedByHand: byHand,
            reachedTimeLimit: !byHand && !sat,
            trackedShare: runningFrames > 0 ? Double(seenFrames) / Double(runningFrames) : 0
        )
        phase = .finished(result)
        return result
    }
}

/// The thigh (and knee) of the side the detector sees better, in the image. Shared by the chair tests.
struct SeatedReading {
    let side: BodySide
    let thigh: Double
    let knee: Double?

    private static let thigh = Measure.fromVertical(from: "hip", to: "knee")
    private static let knee = Measure.flexion(a: "hip", vertex: "knee", b: "ankle")

    /// In a side view the far leg is hidden behind the near one and comes with lower confidence.
    static func read(_ pose: Pose) -> SeatedReading? {
        let readings: [(reading: SeatedReading, confidence: Double)] = BodySide.allCases.compactMap { side in
            guard let thigh = thigh.value(in: pose, side: side, space: .image) else { return nil }
            let reading = SeatedReading(side: side, thigh: thigh, knee: knee.value(in: pose, side: side, space: .image))
            let confidence = pose.confidence(of: [Joint.hip(side), Joint.knee(side)]) ?? 0
            // A side with its ankle in view is the better one when confidence ties.
            return (reading, confidence + (reading.knee == nil ? 0 : 0.001))
        }
        return readings.max { $0.confidence < $1.confidence }?.reading
    }
}

/// What a Timed Up and Go measured.
public struct TimedUpAndGoResult: Sendable, Equatable, Codable {
    /// From "go" to seated again, in seconds.
    public let seconds: Double
    /// From "go" to standing. nil when standing wasn't seen.
    public let riseSeconds: Double?
    /// From the last moment seen standing to seated. nil when the test didn't end seated in view.
    public let sitSeconds: Double?
    /// Stopped with the button rather than by sitting down in view.
    public let endedByHand: Bool
    /// Ran out of time without sitting down.
    public let reachedTimeLimit: Bool
    /// Share of the test's frames where the hip and knee were seen, 0...1. The walk is often out of view.
    public let trackedShare: Double

    public init(seconds: Double, riseSeconds: Double?, sitSeconds: Double?, endedByHand: Bool,
                reachedTimeLimit: Bool, trackedShare: Double) {
        self.seconds = seconds
        self.riseSeconds = riseSeconds
        self.sitSeconds = sitSeconds
        self.endedByHand = endedByHand
        self.reachedTimeLimit = reachedTimeLimit
        self.trackedShare = trackedShare
    }

    /// CDC STEADI: 12 seconds or more means a higher risk of falling.
    public var atFallRisk: Bool { TimedUpAndGoNorms.isAtFallRisk(seconds: seconds) }
}

/// Reference for the Timed Up and Go, from CDC STEADI ("Assessment: Timed Up & Go").
public enum TimedUpAndGoNorms {
    /// Seconds at or above which an older adult is at risk of falling.
    public static let fallRiskCutoff = 12.0

    public static func isAtFallRisk(seconds: Double) -> Bool { seconds >= fallRiskCutoff }
}

/// What the patient walks with, noted with each result (STEADI asks for it).
public enum WalkingAid: String, Sendable, Codable, CaseIterable {
    case none, cane, walker
}

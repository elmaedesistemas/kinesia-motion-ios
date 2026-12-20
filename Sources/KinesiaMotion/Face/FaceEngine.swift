//
//  FaceEngine.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 5/12/26.
//
//  Counts facial movements and measures how much each side moves, against the patient's own rest.
//

import Foundation

/// One finished facial movement.
public struct FaceRep: Sendable, Equatable {
    /// Largest change from rest on each side, in the movement's units.
    public let left: Double
    public let right: Double
    /// 0...100: the weaker side's movement as a share of the stronger side's. 100 = both alike.
    public let symmetry: Double
    /// The side that moved less, nil when both moved the same (within `FaceEngine.evenMargin`).
    public let weaker: BodySide?
    public let duration: TimeInterval
    /// A hand was over the face during the rep: the patient helped the weak side. It counts as done,
    /// but its numbers aren't the face's own movement, so it stays out of `averageSymmetry`.
    public let assisted: Bool
    /// Guided attempts only: neither side moved past the noise (`movement.low`), so there is no
    /// symmetry to tell (`symmetry` is 0, `weaker` nil). It is still a result: each side's movement
    /// is kept as measured, 0 or below included. It stays out of `averageSymmetry`.
    public let isStill: Bool
    /// What the watched region (`FaceMovement.watches`) did near the movement's peak, graded. nil when
    /// the detector doesn't give the eye lids and mouth corners.
    public let synkinesis: FaceSynkinesis?
    /// `FaceLibrary.eyeClosure` only: how far each eye closed. nil for the other movements.
    public let eyeClosure: FaceEyeClosure?

    public init(left: Double, right: Double, symmetry: Double, weaker: BodySide?, duration: TimeInterval,
                assisted: Bool = false, isStill: Bool = false, synkinesis: FaceSynkinesis? = nil,
                eyeClosure: FaceEyeClosure? = nil) {
        self.left = left
        self.right = right
        self.symmetry = symmetry
        self.weaker = weaker
        self.duration = duration
        self.assisted = assisted
        self.isStill = isStill
        self.synkinesis = synkinesis
        self.eyeClosure = eyeClosure
    }

    /// The same rep with its synkinesis and eye closure.
    func with(_ extras: (FaceSynkinesis?, FaceEyeClosure?)) -> FaceRep {
        FaceRep(left: left, right: right, symmetry: symmetry, weaker: weaker, duration: duration,
                assisted: assisted, isStill: isStill, synkinesis: extras.0, eyeClosure: extras.1)
    }
}

/// Timing of guided attempts: the patient moves when told and relaxes when told, and each attempt
/// is measured whatever it reached. For a test, where a weak side that barely moves is the result
/// and not a missed rep.
public struct FaceGuide: Sendable, Equatable {
    /// Seconds to move (the instruction is spoken at the start).
    public var move: TimeInterval
    /// Seconds to relax before the next attempt.
    public var relax: TimeInterval

    public init(move: TimeInterval = 4, relax: TimeInterval = 3) {
        self.move = move
        self.relax = relax
    }
}

/// What happened on this frame. The app reacts (voice, UI).
public enum FaceEvent: Sendable, Equatable {
    /// The rest was learned: movements count from now on.
    case restReady
    /// Guided attempts: move now. The attempt ends with `.repCompleted` after `FaceGuide.move`.
    case attemptStarted
    case repCompleted(FaceRep)
    /// The head turned or tilted too much (`true`), or came back to facing the camera (`false`).
    /// While turned, frames are skipped: turning fakes asymmetry.
    case headTurnChanged(Bool)
    /// The face came into view or left it.
    case faceVisibilityChanged(Bool)
    /// A hand came over the face (`true`) or left it (`false`). Reps meanwhile are marked assisted.
    case handOverFaceChanged(Bool)
}

/// Turns a stream of face frames into movements with a symmetry per side.
/// Pure value type: no camera, no UI, fully testable. Same idea as `RepEngine`, for the face.
///
/// 1. The first `restFrames` frames facing the camera are the rest. Every side is then measured as a
///    change from it, which cancels each face's natural asymmetry and the detector's per-side bias.
/// 2. A movement starts when either side passes `movement.low` and is over when both are back under it.
///    It counts when the stronger side passed `movement.high`. With `countedSide`, only that side's
///    movement starts, ends and counts it.
/// 3. Frames with the head turned or tilted are skipped.
/// 4. A rep with a hand over the face at any point is marked assisted.
/// 5. Each rep also reads the part of the face the movement shouldn't move (`FaceSynkinesis`) and,
///    when closing the eyes, how far each eye closed (`FaceEyeClosure`), against the same rest.
///
/// With a `guide`, step 2 changes: there are no thresholds. Attempts follow the clock (move, relax,
/// move…) and each one keeps each side's largest change from rest, whatever it is: 0 and negative
/// values are results too. An attempt where neither side passed `movement.low` is `isStill`.
public struct FaceEngine: Sendable {
    public private(set) var movement: FaceMovement
    /// Guided attempts instead of counting by thresholds. Set it before the rest is learned.
    public var guide: FaceGuide?
    /// Counting by thresholds only: the side being trained. A rep starts, ends and counts by this
    /// side's movement, so the other side moving alone doesn't count. nil = either side (the one that
    /// moves more). Guided attempts ignore it: they measure both sides.
    public var countedSide: BodySide?

    /// Frames facing the camera that make up the rest (~0.7 s at 30 FPS).
    public var restFrames = 20
    /// Most head turn (eye spans, see `Face.turn`) before frames are skipped. ~0.12 ≈ 12°.
    public var maximumTurn = 0.12
    /// Most head tilt (degrees) before frames are skipped.
    public var maximumTilt = 8.0
    /// Fewest frames in a movement for it to count.
    public var minimumFrames = 4
    /// Peaks closer than this share of the stronger one have no weaker side.
    public var evenMargin = 0.1

    public private(set) var reps: [FaceRep] = []
    /// Live change from rest per side, nil before the rest or without a usable frame.
    public private(set) var current: (left: Double, right: Double)?
    public private(set) var isRestReady = false
    public private(set) var isHeadTurned = false
    public private(set) var isFaceVisible = false
    public private(set) var isHandOverFace = false

    private var restLeft: [Double] = []
    private var restRight: [Double] = []
    private var rest: (left: Double, right: Double)?
    private var restExtras: [FaceExtras] = []
    private var extrasRest: FaceExtras?
    private var samples: [FaceExtraSample] = []
    private var inRep = false
    private var repStart: TimeInterval = 0
    private var peakLeft = 0.0
    private var peakRight = 0.0
    private var frames = 0
    private var assisted = false
    /// Guided: when the next attempt starts (camera time).
    private var nextAttempt: TimeInterval?

    public init(movement: FaceMovement) {
        self.movement = movement
    }

    /// Mean symmetry of the unassisted reps, nil before the first one.
    public var averageSymmetry: Double? {
        let own = reps.filter { !$0.assisted && !$0.isStill }
        return own.isEmpty ? nil : own.map(\.symmetry).reduce(0, +) / Double(own.count)
    }

    /// Switch movement. Each movement reads a different signal, so its rest is learned again.
    public mutating func configure(movement: FaceMovement) {
        self.movement = movement
        restLeft = []
        restRight = []
        rest = nil
        restExtras = []
        extrasRest = nil
        isRestReady = false
        nextAttempt = nil
        resetRep()
        reps = []
        current = nil
    }

    public mutating func reset() {
        configure(movement: movement)
    }

    public mutating func process(_ frame: FaceFrame) -> [FaceEvent] {
        var events: [FaceEvent] = []

        let visible = !frame.isEmpty
        if visible != isFaceVisible {
            isFaceVisible = visible
            events.append(.faceVisibilityChanged(visible))
        }
        guard visible else {
            current = nil
            return events
        }
        if frame.isHandOverFace != isHandOverFace {
            isHandOverFace = frame.isHandOverFace
            events.append(.handOverFaceChanged(frame.isHandOverFace))
        }

        let turn = Face.turn(in: frame) ?? 0
        let tilt = Face.tilt(in: frame) ?? 0
        let turned = abs(turn) > maximumTurn || tilt > maximumTilt
        if turned != isHeadTurned {
            isHeadTurned = turned
            events.append(.headTurnChanged(turned))
        }
        guard !turned,
              let left = movement.signal.value(in: frame, side: .left),
              let right = movement.signal.value(in: frame, side: .right) else {
            current = nil
            return events
        }

        let extras = FaceExtras.read(frame)

        // 1. Learn the rest.
        guard let rest else {
            restLeft.append(left)
            restRight.append(right)
            if let extras { restExtras.append(extras) }
            if restLeft.count >= restFrames, let l = restLeft.median, let r = restRight.median {
                self.rest = (l, r)
                extrasRest = FaceExtras.median(of: restExtras)
                isRestReady = true
                nextAttempt = frame.timestamp
                events.append(.restReady)
            }
            return events
        }

        // 2. Change from rest, per side.
        let dl = left - rest.left
        let dr = right - rest.right
        current = (dl, dr)
        func sample() {
            guard let extras, let extrasRest else { return }
            samples.append(FaceExtraSample(activity: max(dl, dr), closing: extras.closing(from: extrasRest),
                                           shift: extras.cornerShift(from: extrasRest)))
        }
        if let guide {
            if inRep || frame.timestamp >= (nextAttempt ?? frame.timestamp) { sample() }
            return events + attempt(frame, dl: dl, dr: dr, guide: guide)
        }
        let active = countedSide.map { $0 == .left ? dl : dr } ?? max(dl, dr)

        // 3. Count.
        if !inRep, active > movement.low {
            inRep = true
            repStart = frame.timestamp
        }
        guard inRep else { return events }
        sample()
        frames += 1
        if frame.isHandOverFace { assisted = true }
        peakLeft = max(peakLeft, dl)
        peakRight = max(peakRight, dr)

        if active < movement.low {
            let duration = frame.timestamp - repStart
            let stronger = max(peakLeft, peakRight)
            let counted = countedSide.map { $0 == .left ? peakLeft : peakRight } ?? stronger
            if counted >= movement.high, frames >= minimumFrames {
                let weakerPeak = max(0, min(peakLeft, peakRight))
                let symmetry = 100 * weakerPeak / stronger
                let weaker: BodySide? = stronger - weakerPeak <= evenMargin * stronger
                    ? nil : (peakLeft < peakRight ? .left : .right)
                let rep = FaceRep(left: peakLeft, right: peakRight, symmetry: symmetry, weaker: weaker,
                                  duration: duration, assisted: assisted)
                    .with(FaceExtraSample.measure(samples, movement: movement, weaker: weaker))
                reps.append(rep)
                events.append(.repCompleted(rep))
            }
            resetRep()
        }
        return events
    }

    /// Guided: start, measure and end attempts by the clock.
    private mutating func attempt(_ frame: FaceFrame, dl: Double, dr: Double, guide: FaceGuide) -> [FaceEvent] {
        var events: [FaceEvent] = []
        if !inRep {
            guard frame.timestamp >= (nextAttempt ?? frame.timestamp) else { return events }
            inRep = true
            repStart = frame.timestamp
            peakLeft = -.infinity
            peakRight = -.infinity
            events.append(.attemptStarted)
        }
        frames += 1
        if frame.isHandOverFace { assisted = true }
        peakLeft = max(peakLeft, dl)
        peakRight = max(peakRight, dr)

        let duration = frame.timestamp - repStart
        guard duration >= guide.move else { return events }
        // Too few frames facing the camera (head turned, face lost): measure it again.
        if frames >= minimumFrames {
            let base = guidedRep(duration: duration)
            let rep = base.with(FaceExtraSample.measure(samples, movement: movement, weaker: base.weaker))
            reps.append(rep)
            events.append(.repCompleted(rep))
        }
        resetRep()
        nextAttempt = frame.timestamp + guide.relax
        return events
    }

    private func guidedRep(duration: TimeInterval) -> FaceRep {
        let stronger = max(peakLeft, peakRight)
        guard stronger >= movement.low else {
            return FaceRep(left: peakLeft, right: peakRight, symmetry: 0, weaker: nil, duration: duration,
                           assisted: assisted, isStill: true)
        }
        let weakerPeak = max(0, min(peakLeft, peakRight))
        let weaker: BodySide? = stronger - weakerPeak <= evenMargin * stronger
            ? nil : (peakLeft < peakRight ? .left : .right)
        return FaceRep(left: peakLeft, right: peakRight, symmetry: min(100, 100 * weakerPeak / stronger),
                       weaker: weaker, duration: duration, assisted: assisted)
    }

    private mutating func resetRep() {
        inRep = false
        peakLeft = 0
        peakRight = 0
        frames = 0
        assisted = false
        samples = []
    }
}

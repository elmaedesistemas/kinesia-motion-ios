//
//  FaceMovement.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 5/12/26.
//
//  The facial movements of the Sunnybrook scale and how each side of each one is measured.
//

import CoreGraphics
import Foundation

/// What we read on each side of the face for a movement. Pure data: it can live in JSON.
public enum FaceSignal: Sendable, Hashable, Codable {
    /// An expression coefficient (0...1), one name per side.
    case blendshape(left: String, right: String)
    /// A distance that shrinks with the movement (e.g. nostril to inner eye corner when wrinkling
    /// the nose), in units of the outer eye-corner distance. Reads as how much it shrank.
    case shrinks(left: [Int], right: [Int])
    /// A point moving toward the face's midline (the perpendicular bisector of the outer eye corners),
    /// in eye spans. Reads as the negated distance to the midline, so it grows as the point moves in.
    /// Unlike `.shrinks` against a point that moves too (the lip center), the midline stays put: in
    /// facial palsy the healthy side pushes the lips across, and a moving reference credited the weak side.
    case towardMidline(left: Int, right: Int)
    /// A point rising toward the eye line (the line through the outer eye corners), in eye spans.
    /// Reads as the negated distance below the line. Squinting barely moves the outer corners, so it
    /// doesn't leak into it the way it does into the inner corner.
    case towardEyeLine(left: Int, right: Int)

    /// The raw value on one side, or nil when the frame lacks what it needs.
    /// For `.shrinks` the value is the negated distance, so it grows with the movement too.
    public func value(in frame: FaceFrame, side: BodySide) -> Double? {
        switch self {
        case let .blendshape(left, right):
            return frame.blendshapes[side == .left ? left : right]
        case let .shrinks(left, right):
            let pair = side == .left ? left : right
            guard pair.count == 2, let a = frame[pair[0]], let b = frame[pair[1]],
                  let scale = Face.eyeSpan(in: frame) else { return nil }
            return -Double(hypot(a.x - b.x, a.y - b.y)) / scale
        case let .towardMidline(left, right):
            guard let point = frame[side == .left ? left : right], let axes = Face.axes(in: frame) else { return nil }
            return -abs(axes.across(point))
        case let .towardEyeLine(left, right):
            guard let point = frame[side == .left ? left : right], let axes = Face.axes(in: frame) else { return nil }
            return -abs(axes.down(point))
        }
    }
}

/// One facial movement: how to read it and when it counts.
public struct FaceMovement: Identifiable, Sendable, Hashable, Codable {
    /// Stable id, e.g. "face.smile". Saved in sessions, never rename.
    public let id: String
    public let signal: FaceSignal
    /// Change from rest (in the signal's units) above which the movement starts, and below which
    /// it is over. A rep counts once the stronger side passed `high` and both came back under `low`.
    public let low: Double
    public let high: Double

    public init(id: String, signal: FaceSignal, low: Double, high: Double) {
        self.id = id
        self.signal = signal
        self.low = low
        self.high = high
    }
}

/// The facial movements. The first five are Sunnybrook's voluntary movements, with thresholds from a
/// healthy face on video (5/12/26).
public enum FaceLibrary {
    /// Raise the eyebrows (forehead wrinkle).
    public static let browRaise = FaceMovement(
        id: "face.browRaise",
        signal: .blendshape(left: "browOuterUpLeft", right: "browOuterUpRight"),
        low: 0.15, high: 0.4
    )

    /// Close the eyes (tightly, as the physio's sheet asks). The blink coefficient has a resting bias per side, so it's read as a
    /// change from this session's rest.
    public static let eyeClosure = FaceMovement(
        id: "face.eyeClosure",
        signal: .blendshape(left: "eyeBlinkLeft", right: "eyeBlinkRight"),
        low: 0.15, high: 0.35
    )

    /// Smile showing the teeth.
    public static let smile = FaceMovement(
        id: "face.smile",
        signal: .blendshape(left: "mouthSmileLeft", right: "mouthSmileRight"),
        low: 0.15, high: 0.35
    )

    /// Wrinkle the nose (snarl). The `noseSneer` coefficients stay near 0 on MediaPipe, so it's read
    /// from the points: the nostril rises toward the eye line. Thresholds sit well above the point
    /// noise (~0.007 eye spans on a patient video, 5/12/26), which used to count noise as reps.
    public static let noseWrinkle = FaceMovement(
        id: "face.noseWrinkle",
        signal: .towardEyeLine(left: FaceLandmark.leftNostril, right: FaceLandmark.rightNostril),
        low: 0.02, high: 0.04
    )

    /// Pucker the lips (whistle): each mouth corner moves toward the face's midline. With a facial
    /// palsy the weak corner stays put or is pushed out by the healthy side (patient video, 5/12/26).
    public static let lipPucker = FaceMovement(
        id: "face.lipPucker",
        signal: .towardMidline(left: FaceLandmark.leftMouthCorner, right: FaceLandmark.rightMouthCorner),
        low: 0.015, high: 0.03
    )

    // The rest of a Bell's palsy home sheet (physio's sheet, 5/12/26), read from MediaPipe's
    // per-side expression coefficients. Thresholds are provisional: set above the resting noise of a
    // patient video, not yet checked against a healthy face doing each one.

    /// Frown: pull the eyebrows down and together.
    public static let browDown = FaceMovement(
        id: "face.browDown",
        signal: .blendshape(left: "browDownLeft", right: "browDownRight"),
        low: 0.15, high: 0.35
    )

    /// Raise the upper lip, showing the upper teeth.
    public static let upperLipRaise = FaceMovement(
        id: "face.upperLipRaise",
        signal: .blendshape(left: "mouthUpperUpLeft", right: "mouthUpperUpRight"),
        low: 0.15, high: 0.35
    )

    /// Smile with the lips closed. Same coefficient as `smile`, kept apart so the physio sees each.
    public static let closedSmile = FaceMovement(
        id: "face.closedSmile",
        signal: .blendshape(left: "mouthSmileLeft", right: "mouthSmileRight"),
        low: 0.12, high: 0.3
    )

    /// Show the lower teeth: pull the lower lip down.
    public static let lowerLipDown = FaceMovement(
        id: "face.lowerLipDown",
        signal: .blendshape(left: "mouthLowerDownLeft", right: "mouthLowerDownRight"),
        low: 0.15, high: 0.35
    )

    /// Pout: turn the mouth corners down.
    public static let pout = FaceMovement(
        id: "face.pout",
        signal: .blendshape(left: "mouthFrownLeft", right: "mouthFrownRight"),
        low: 0.1, high: 0.25
    )

    /// Press the lips together.
    public static let lipPress = FaceMovement(
        id: "face.lipPress",
        signal: .blendshape(left: "mouthPressLeft", right: "mouthPressRight"),
        low: 0.1, high: 0.25
    )

    /// In session order: top of the face to the bottom.
    public static let all: [FaceMovement] = [
        browRaise, browDown, eyeClosure, noseWrinkle, smile, closedSmile,
        upperLipRaise, lowerLipDown, pout, lipPucker, lipPress,
    ]

    public static func movement(id: String) -> FaceMovement? {
        all.first { $0.id == id }
    }
}

/// Face geometry shared by the measures and the head check.
public enum Face {
    /// The face's own axes: origin between the outer eye corners, `across` along the eye line
    /// (positive toward the patient's left eye), `down` perpendicular to it, both in eye spans.
    /// Head roll and camera distance cancel out.
    public struct Axes: Sendable {
        let origin: CGPoint
        let unit: CGVector
        let span: Double

        /// Signed distance from the midline, in eye spans.
        public func across(_ point: CGPoint) -> Double {
            Double((point.x - origin.x) * unit.dx + (point.y - origin.y) * unit.dy) / span
        }

        /// Signed distance from the eye line, in eye spans.
        public func down(_ point: CGPoint) -> Double {
            Double(-(point.x - origin.x) * unit.dy + (point.y - origin.y) * unit.dx) / span
        }
    }

    public static func axes(in frame: FaceFrame) -> Axes? {
        guard let left = frame[FaceLandmark.leftEyeOuter], let right = frame[FaceLandmark.rightEyeOuter],
              let span = eyeSpan(in: frame) else { return nil }
        let unit = CGVector(dx: (left.x - right.x) / span, dy: (left.y - right.y) / span)
        return Axes(origin: CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2), unit: unit, span: span)
    }

    /// Distance between the outer eye corners: the face's own ruler, so the camera distance cancels out.
    public static func eyeSpan(in frame: FaceFrame) -> Double? {
        guard let left = frame[FaceLandmark.leftEyeOuter], let right = frame[FaceLandmark.rightEyeOuter] else { return nil }
        let span = Double(hypot(left.x - right.x, left.y - right.y))
        return span > 0 ? span : nil
    }

    /// How far the head is turned (yaw): the nose tip's offset from the eye corners' midpoint, in eye
    /// spans. 0 facing the camera, about ±0.3 at 30°. Sign: positive toward the patient's left in the image.
    public static func turn(in frame: FaceFrame) -> Double? {
        guard let left = frame[FaceLandmark.leftEyeOuter], let right = frame[FaceLandmark.rightEyeOuter],
              let nose = frame[FaceLandmark.noseTip], let span = eyeSpan(in: frame) else { return nil }
        let middle = (left.x + right.x) / 2
        // Along the eye line: positive toward the left eye.
        let axis = (left.x - right.x) >= 0 ? 1.0 : -1.0
        return axis * Double(nose.x - middle) / span
    }

    /// How tilted the head is (roll): the eye line against level, in degrees, 0 when level.
    public static func tilt(in frame: FaceFrame) -> Double? {
        guard let left = frame[FaceLandmark.leftEyeOuter], let right = frame[FaceLandmark.rightEyeOuter] else { return nil }
        let dx = abs(Double(left.x - right.x)), dy = abs(Double(left.y - right.y))
        guard dx + dy > 0 else { return nil }
        return atan2(dy, dx) * 180 / .pi
    }
}

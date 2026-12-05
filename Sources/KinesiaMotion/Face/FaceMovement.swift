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

/// The Sunnybrook voluntary movements. Thresholds come from a healthy face on video (5/12/26).
public enum FaceLibrary {
    /// Raise the eyebrows (forehead wrinkle).
    public static let browRaise = FaceMovement(
        id: "face.browRaise",
        signal: .blendshape(left: "browOuterUpLeft", right: "browOuterUpRight"),
        low: 0.15, high: 0.4
    )

    /// Close the eyes gently. The blink coefficient has a resting bias per side, so it's read as a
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
    /// from the points: the nostril rises toward the inner eye corner.
    public static let noseWrinkle = FaceMovement(
        id: "face.noseWrinkle",
        signal: .shrinks(left: [FaceLandmark.leftNostril, FaceLandmark.leftEyeInner],
                         right: [FaceLandmark.rightNostril, FaceLandmark.rightEyeInner]),
        low: 0.012, high: 0.03
    )

    /// Pucker the lips (whistle). Each mouth corner moves toward the center of the lip.
    public static let lipPucker = FaceMovement(
        id: "face.lipPucker",
        signal: .shrinks(left: [FaceLandmark.leftMouthCorner, FaceLandmark.upperLip],
                         right: [FaceLandmark.rightMouthCorner, FaceLandmark.upperLip]),
        low: 0.012, high: 0.03
    )

    public static let all: [FaceMovement] = [browRaise, eyeClosure, smile, noseWrinkle, lipPucker]

    public static func movement(id: String) -> FaceMovement? {
        all.first { $0.id == id }
    }
}

/// Face geometry shared by the measures and the head check.
public enum Face {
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

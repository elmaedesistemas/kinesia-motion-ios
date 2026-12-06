//
//  FaceFrame.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 5/12/26.
//
//  One frame of a face, as any detector gives it: mesh points and expression coefficients.
//

import CoreGraphics
import Foundation

/// One frame of a face. Sides are always the patient's: a provider that sees a mirror image
/// (a selfie preview, a mirrored recording) swaps them before handing the frame over.
///
/// - `points`: face mesh landmarks by index, in pixels, y down. The indices are MediaPipe Face Mesh's
///   (478 points); only the ones `FaceMovement` and `FaceEngine` use need to be there.
/// - `blendshapes`: expression coefficients 0...1 by ARKit/MediaPipe name (`mouthSmileLeft`…),
///   where "Left" is the patient's left.
/// - `isHandOverFace`: a hand covers part of the face (the patient helping the weak side with a
///   finger, as physios often ask). The face detector still guesses the hidden points, so reps done
///   like this are marked assisted and left out of the symmetry. Providers that can't tell leave it false.
/// - An empty frame (no points) means no face in view.
public struct FaceFrame: Sendable, Equatable {
    public var points: [Int: CGPoint]
    public var blendshapes: [String: Double]
    public var timestamp: TimeInterval
    public var isHandOverFace: Bool

    public init(points: [Int: CGPoint], blendshapes: [String: Double] = [:], timestamp: TimeInterval,
                isHandOverFace: Bool = false) {
        self.points = points
        self.blendshapes = blendshapes
        self.timestamp = timestamp
        self.isHandOverFace = isHandOverFace
    }

    public var isEmpty: Bool { points.isEmpty }

    public subscript(_ index: Int) -> CGPoint? { points[index] }

    /// The same frame with left and right swapped: for a detector that saw a mirror image (a selfie
    /// preview, a mirrored recording), whose "left" is the patient's right. Points stay where they
    /// are in the image; only which side each one belongs to changes.
    public func swappingSides() -> FaceFrame {
        var swapped: [Int: CGPoint] = [:]
        for (index, point) in points {
            swapped[FaceLandmark.mirror[index] ?? index] = point
        }
        var shapes: [String: Double] = [:]
        for (name, value) in blendshapes {
            let other = name.hasSuffix("Left") ? String(name.dropLast(4)) + "Right"
                : name.hasSuffix("Right") ? String(name.dropLast(5)) + "Left" : name
            shapes[other] = value
        }
        return FaceFrame(points: swapped, blendshapes: shapes, timestamp: timestamp, isHandOverFace: isHandOverFace)
    }
}

/// Live face frames, from a camera or a recording.
public protocol FaceProvider: Sendable {
    /// A fresh stream of face frames. Every call starts a new stream.
    func faces() -> AsyncStream<FaceFrame>
}

/// Face mesh indices the SDK reads (MediaPipe Face Mesh numbering, patient's sides).
public enum FaceLandmark {
    public static let leftEyeOuter = 263, rightEyeOuter = 33
    public static let leftEyeInner = 362, rightEyeInner = 133
    public static let leftEyeTop = 386, rightEyeTop = 159
    public static let leftEyeBottom = 374, rightEyeBottom = 145
    public static let leftBrow = 334, rightBrow = 105
    public static let leftMouthCorner = 291, rightMouthCorner = 61
    public static let leftNostril = 327, rightNostril = 98
    public static let noseTip = 1
    public static let upperLip = 13

    /// Each used index and its counterpart on the other side (the nose tip and lip center map to themselves).
    public static let mirror: [Int: Int] = {
        let pairs = [(leftEyeOuter, rightEyeOuter), (leftEyeInner, rightEyeInner), (leftEyeTop, rightEyeTop),
                     (leftEyeBottom, rightEyeBottom), (leftBrow, rightBrow), (leftMouthCorner, rightMouthCorner),
                     (leftNostril, rightNostril)]
        var map: [Int: Int] = [:]
        for (a, b) in pairs { map[a] = b; map[b] = a }
        return map
    }()

    /// Every index the SDK uses, for providers that only want to copy those.
    public static let used: [Int] = [
        leftEyeOuter, rightEyeOuter, leftEyeInner, rightEyeInner, leftEyeTop, rightEyeTop,
        leftEyeBottom, rightEyeBottom, leftBrow, rightBrow, leftMouthCorner, rightMouthCorner,
        leftNostril, rightNostril, noseTip, upperLip
    ]
}

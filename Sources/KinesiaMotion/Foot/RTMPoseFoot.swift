//
//  RTMPoseFoot.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 17/12/26.
//
//  What goes around RTMPose-s (MMPose, Halpe's 26 points) to find the big and small toe: the crop
//  it looks at, its input and how to read its output. Running the model is the app's job (ONNX
//  Runtime with `end2end.onnx`); this part is pure math, so it can be tested and shared.
//

import CoreGraphics
import Foundation

public enum RTMPoseFoot {
    /// The model's input, in pixels: 192 wide, 256 high, RGB, channels first.
    public static let inputWidth = 192
    public static let inputHeight = 256
    /// Points per person in Halpe's set.
    public static let keypointCount = 26
    /// SimCC bins per input pixel: the x output has 384 bins, the y output 512.
    public static let splitRatio = 2.0
    /// Normalization of each channel (R, G, B) before the model: (value − mean) / std.
    public static let mean: [Float] = [123.675, 116.28, 103.53]
    public static let std: [Float] = [58.395, 57.12, 57.375]
    /// Below this score a toe is left out, like any other unsure point.
    public static let minimumScore = 0.3

    /// Halpe's index of each toe the SDK takes. The heel stays the body detector's.
    static let toes: [(joint: Joint, index: Int)] = [
        (.leftBigToe, 20), (.rightBigToe, 21), (.leftSmallToe, 22), (.rightSmallToe, 23)
    ]

    /// One point of the model's output, in the input's pixels, with its score.
    public struct Keypoint: Sendable, Equatable {
        public let x: Double
        public let y: Double
        public let score: Double

        public init(x: Double, y: Double, score: Double) {
            self.x = x
            self.y = y
            self.score = score
        }
    }

    /// The part of the image the model sees, with the input's shape (3:4).
    public struct Crop: Sendable, Equatable {
        /// In image pixels.
        public let rect: CGRect

        /// Around a box (the legs), grown by `padding` and widened or heightened to 3:4, as MMPose
        /// does before RTMPose (`TopDownGetBboxCenterScale`, padding 1.25).
        public init(around box: CGRect, padding: Double = 1.25) {
            var width = Double(box.width) * padding
            var height = Double(box.height) * padding
            let aspect = Double(RTMPoseFoot.inputWidth) / Double(RTMPoseFoot.inputHeight)
            if width > height * aspect { height = width / aspect } else { width = height * aspect }
            rect = CGRect(x: Double(box.midX) - width / 2, y: Double(box.midY) - height / 2, width: width, height: height)
        }

        /// A point of the input (0...192, 0...256) in image pixels.
        public func imagePoint(x: Double, y: Double) -> CGPoint {
            CGPoint(
                x: Double(rect.minX) + x * Double(rect.width) / Double(RTMPoseFoot.inputWidth),
                y: Double(rect.minY) + y * Double(rect.height) / Double(RTMPoseFoot.inputHeight)
            )
        }
    }

    /// The box around both lower legs: knees, ankles, heels and toe tips that are in view.
    /// nil without a knee and an ankle, the least that tells where the legs are.
    public static func legBox(in pose: Pose) -> CGRect? {
        let joints: [Joint] = [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle, .leftHeel, .rightHeel, .leftToe, .rightToe]
        let hasKnee = pose[.leftKnee] != nil || pose[.rightKnee] != nil
        let hasAnkle = pose[.leftAnkle] != nil || pose[.rightAnkle] != nil
        guard hasKnee, hasAnkle else { return nil }
        let points = joints.compactMap { pose[$0] }
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        // Toes stick out past the landmarks: give the feet room on every side.
        let margin = max(maxX - minX, maxY - minY) * 0.1
        return CGRect(x: minX - margin, y: minY - margin, width: maxX - minX + 2 * margin, height: maxY - minY + 2 * margin)
    }

    /// Reads the SimCC output: for each point, the strongest bin along x and along y. The score is
    /// the weaker of the two peaks, as MMPose does. `simccX` holds 26 × 384 values, `simccY` 26 × 512.
    public static func decode(simccX: [Float], simccY: [Float]) -> [Keypoint] {
        let binsX = Int(Double(inputWidth) * splitRatio), binsY = Int(Double(inputHeight) * splitRatio)
        guard simccX.count >= keypointCount * binsX, simccY.count >= keypointCount * binsY else { return [] }
        return (0..<keypointCount).map { k in
            let (ix, vx) = peak(simccX, from: k * binsX, count: binsX)
            let (iy, vy) = peak(simccY, from: k * binsY, count: binsY)
            return Keypoint(x: Double(ix) / splitRatio, y: Double(iy) / splitRatio, score: Double(min(vx, vy)))
        }
    }

    /// The pose with the toes the model found. `mirrored`: the image the model saw is flipped
    /// (front camera), so its "left" is the patient's right. Unsure toes are left out.
    public static func adding(_ keypoints: [Keypoint], seenIn crop: Crop, to pose: Pose, mirrored: Bool = false) -> Pose {
        var result = pose
        for (joint, index) in toes where index < keypoints.count {
            let point = keypoints[index]
            let target = mirrored ? joint.flipped : joint
            result.points[target] = nil
            result.confidence[target] = nil
            guard point.score >= minimumScore else { continue }
            result.points[target] = crop.imagePoint(x: point.x, y: point.y)
            result.confidence[target] = min(1, point.score)
        }
        return result
    }

    private static func peak(_ values: [Float], from start: Int, count: Int) -> (index: Int, value: Float) {
        var best = 0, value = -Float.infinity
        for i in 0..<count where values[start + i] > value {
            value = values[start + i]
            best = i
        }
        return (best, value)
    }
}

private extension Joint {
    /// The same toe on the other foot.
    var flipped: Joint {
        switch self {
        case .leftBigToe: .rightBigToe
        case .rightBigToe: .leftBigToe
        case .leftSmallToe: .rightSmallToe
        case .rightSmallToe: .leftSmallToe
        default: self
        }
    }
}

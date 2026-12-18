//
//  MediaPipeRecording.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 13/12/26.
//
//  Poses read from MediaPipe's Pose Landmarker, saved by Validation/mediapipe/extract_poses.py, so
//  kinesia-validate measures with the same detector and model as the Kinesia apps. MediaPipe's
//  iOS framework doesn't run on macOS, so the detection runs in Python and this file turns its
//  output into `Pose` values exactly as the app's `MediaPipePoseProvider` does.
//

import CoreGraphics
import Foundation
import KinesiaMotion

/// One video's landmarks, as `extract_poses.py` writes them (`<video>.mediapipe.json`).
public struct MediaPipeRecording: Decodable, Sendable {
    public struct Frame: Decodable, Sendable {
        /// Seconds from the start of the video.
        public let t: Double
        /// The 33 BlazePose landmarks as `[x, y, visibility]`, x and y normalized to the upright
        /// image (0...1, y down). Empty when nobody was detected on that frame.
        public let landmarks: [[Double]]
    }

    /// Size of the upright frames, in pixels.
    public let width: Double
    public let height: Double
    public let frames: [Frame]
    /// Which model made it, for the report (e.g. "pose_landmarker_full.task").
    public let model: String?

    public static func load(_ url: URL) throws -> MediaPipeRecording {
        try JSONDecoder().decode(MediaPipeRecording.self, from: Data(contentsOf: url))
    }

    /// Where `extract_poses.py` leaves the landmarks of a video: next to it, `<video>.mediapipe.json`.
    public static func url(forVideo video: URL) -> URL {
        video.deletingLastPathComponent().appendingPathComponent(video.lastPathComponent + ".mediapipe.json")
    }

    /// The app's default (`MediaPipePoseProvider.minimumConfidence`).
    public static let minimumConfidence = 0.3

    /// Every frame as a `Pose`, with the app's rules: landmarks at or under `minimumConfidence`
    /// (MediaPipe's visibility) are dropped, sides are swapped on a mirrored video, and neck and root
    /// are the midpoints of the shoulders and the hips. 2D only, as in the app.
    public func poses(mirrored: Bool, minimumConfidence: Double = MediaPipeRecording.minimumConfidence) -> [Pose] {
        let size = CGSize(width: width, height: height)
        return frames.map { frame in
            var points: [Joint: CGPoint] = [:]
            var confidence: [Joint: Double] = [:]
            for (detected, index) in Self.indices where index < frame.landmarks.count {
                let landmark = frame.landmarks[index]
                guard landmark.count >= 2 else { continue }
                let score = landmark.count >= 3 ? landmark[2] : nil
                if let score, score <= minimumConfidence { continue }
                let joint = mirrored ? Self.swapped(detected) : detected
                points[joint] = CGPoint(x: landmark[0] * width, y: landmark[1] * height)
                if let score { confidence[joint] = score }
            }
            func midpoint(_ joint: Joint, _ a: Joint, _ b: Joint) {
                guard let pa = points[a], let pb = points[b] else { return }
                points[joint] = CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2)
                if let ca = confidence[a], let cb = confidence[b] { confidence[joint] = min(ca, cb) }
            }
            midpoint(.neck, .leftShoulder, .rightShoulder)
            midpoint(.root, .leftHip, .rightHip)
            return Pose(points: points, timestamp: frame.t, imageSize: size, confidence: confidence)
        }
    }

    /// BlazePose index of each joint the SDK uses: the same table as the app's `MediaPipePoseProvider`
    /// and the Android SDK's `BlazePose.kt`.
    static let indices: [Joint: Int] = [
        .nose: 0, .leftEye: 2, .rightEye: 5, .leftEar: 7, .rightEar: 8,
        .leftShoulder: 11, .rightShoulder: 12, .leftElbow: 13, .rightElbow: 14,
        .leftWrist: 15, .rightWrist: 16, .leftHip: 23, .rightHip: 24,
        .leftKnee: 25, .rightKnee: 26, .leftAnkle: 27, .rightAnkle: 28,
        .leftHeel: 29, .rightHeel: 30, .leftToe: 31, .rightToe: 32,
    ]

    /// The same joint on the other side (nose, neck and root stay).
    static func swapped(_ joint: Joint) -> Joint {
        switch joint {
        case .leftEye: .rightEye
        case .rightEye: .leftEye
        case .leftEar: .rightEar
        case .rightEar: .leftEar
        case .leftShoulder: .rightShoulder
        case .rightShoulder: .leftShoulder
        case .leftElbow: .rightElbow
        case .rightElbow: .leftElbow
        case .leftWrist: .rightWrist
        case .rightWrist: .leftWrist
        case .leftHip: .rightHip
        case .rightHip: .leftHip
        case .leftKnee: .rightKnee
        case .rightKnee: .leftKnee
        case .leftAnkle: .rightAnkle
        case .rightAnkle: .leftAnkle
        case .leftHeel: .rightHeel
        case .rightHeel: .leftHeel
        case .leftToe: .rightToe
        case .rightToe: .leftToe
        case .leftBigToe: .rightBigToe
        case .rightBigToe: .leftBigToe
        case .leftSmallToe: .rightSmallToe
        case .rightSmallToe: .leftSmallToe
        case .nose, .neck, .root: joint
        }
    }
}

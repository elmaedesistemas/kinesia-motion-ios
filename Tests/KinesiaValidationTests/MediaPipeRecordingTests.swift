//
//  MediaPipeRecordingTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 13/12/26.
//
//  The MediaPipe landmarks saved by extract_poses.py become the same poses the app measures, and
//  the validation keeps the peak the app would save.
//

import Testing
import CoreGraphics
import Foundation
import KinesiaMotion
@testable import KinesiaValidation

@Suite("MediaPipe landmarks for validation")
struct MediaPipeRecordingTests {
    /// 33 landmarks, all hidden, with a right arm (as MediaPipe labels it) bent to `flexion`.
    private func landmarks(flexion: Double, visibility: Double = 0.9) -> [[Double]] {
        var points = Array(repeating: [0.5, 0.5, 0.0], count: 33)
        let r = Double.pi / 180
        // Normalized on a 1000 × 1000 frame: shoulder, elbow 0.1 below, forearm 0.1 long.
        points[12] = [0.5, 0.3, visibility]
        points[14] = [0.5, 0.4, visibility]
        points[16] = [0.5 + 0.1 * sin(flexion * r), 0.4 + 0.1 * cos(flexion * r), visibility]
        return points
    }

    private func recording(_ flexions: [Double], width: Double = 1000, height: Double = 1000) throws -> MediaPipeRecording {
        let frames = flexions.enumerated().map { index, flexion in
            ["t": Double(index) / 30, "landmarks": landmarks(flexion: flexion)] as [String: Any]
        }
        let json: [String: Any] = ["width": width, "height": height, "model": "pose_landmarker_full.task", "frames": frames]
        return try JSONDecoder().decode(MediaPipeRecording.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test("reads the JSON into pixels, y down, with the image size and confidence")
    func readsPoses() throws {
        let poses = try recording([90], width: 720, height: 1280).poses(mirrored: false)
        let pose = try #require(poses.first)
        #expect(pose.imageSize == CGSize(width: 720, height: 1280))
        #expect(pose[.rightShoulder] == CGPoint(x: 360, y: 384))
        #expect(pose.confidence[.rightElbow] == 0.9)
        // Hidden landmarks (visibility 0) are left out, like in the app.
        #expect(pose[.leftShoulder] == nil)
    }

    @Test("landmarks at or under the app's minimum confidence are dropped")
    func dropsDoubtfulPoints() throws {
        let frame = MediaPipeRecording.Frame(t: 0, landmarks: landmarks(flexion: 90, visibility: 0.3))
        let recording = MediaPipeRecording(width: 100, height: 100, frames: [frame], model: nil)
        #expect(recording.poses(mirrored: false).first?[.rightElbow] == nil)
    }

    @Test("a mirrored video swaps the sides, as the app does with the front camera")
    func mirroredSwapsSides() throws {
        let pose = try #require(try recording([90]).poses(mirrored: true).first)
        #expect(pose[.leftElbow] != nil)
        #expect(pose[.rightElbow] == nil)
    }

    @Test("neck and root are the midpoints of the shoulders and the hips")
    func midpoints() throws {
        var points = Array(repeating: [0.0, 0.0, 0.0], count: 33)
        points[11] = [0.4, 0.2, 0.9]; points[12] = [0.6, 0.2, 0.8]
        points[23] = [0.4, 0.6, 0.9]; points[24] = [0.6, 0.6, 0.7]
        let recording = MediaPipeRecording(width: 100, height: 100, frames: [.init(t: 0, landmarks: points)], model: nil)
        let pose = try #require(recording.poses(mirrored: false).first)
        #expect(pose[.neck] == CGPoint(x: 50, y: 20))
        #expect(pose[.root] == CGPoint(x: 50, y: 60))
        #expect(pose.confidence[.root] == 0.7)
    }

    @Test("the measured elbow flexion comes out of the landmarks")
    func measuresTheAngle() throws {
        let poses = try recording(Array(repeating: 100, count: 10)).poses(mirrored: false)
        let peak = try #require(Validation.smoothedPeak(in: poses, exercise: ExerciseLibrary.elbowFlexion, side: .right, space: .image))
        #expect(abs(peak.angle - 100) < 0.01)
        #expect(peak.frames == 10)
    }

    @Test("the app's smoothing: one spike barely moves the peak, a hold reaches its value")
    func smoothedPeakLikeTheApp() throws {
        let spike = try recording([90, 90, 130, 90, 90]).poses(mirrored: false)
        let flinch = try #require(Validation.smoothedPeak(in: spike, exercise: ExerciseLibrary.elbowFlexion, side: .right))
        #expect(abs(flinch.angle - 110) < 0.01)   // 90 + 0.5 × (130 − 90)

        let hold = try recording([60, 80, 100, 120, 120, 120, 120, 120, 120, 120]).poses(mirrored: false)
        let held = try #require(Validation.smoothedPeak(in: hold, exercise: ExerciseLibrary.elbowFlexion, side: .right))
        #expect(held.angle > 119.5 && held.angle <= 120)
    }

    @Test("the landmarks file sits next to the video")
    func landmarksURL() {
        let video = URL(fileURLWithPath: "/tmp/validacion/codo-der-01.mov")
        #expect(MediaPipeRecording.url(forVideo: video).path == "/tmp/validacion/codo-der-01.mov.mediapipe.json")
    }
}

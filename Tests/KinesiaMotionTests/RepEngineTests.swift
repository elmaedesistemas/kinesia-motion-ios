//
//  RepEngineTests.swift
//  KinesiaMotion
//
//  Created by Deivy Mejia Ruiz on 4/10/26.
//

import Foundation
import Testing
@testable import KinesiaMotion

private func makeEngine() -> RepEngine {
    var engine = RepEngine(definition: ExerciseLibrary.elbowFlexion, side: .right)
    engine.smoothing = 1 // deterministic tests
    return engine
}

@Suite("RepEngine")
struct RepEngineTests {
    @Test func cleanRepCounts() {
        var engine = makeEngine()
        let events = oneRep(peak: 130).flatMap { engine.process($0) }

        #expect(engine.count == 1)
        #expect(isClose(engine.reps.first?.peak, 130))
        #expect(events.contains { if case .repCompleted = $0 { true } else { false } })
    }

    @Test func swingingTheShoulderDoesNotCount() {
        var engine = makeEngine()
        let events = oneRep(peak: 130, upperArm: 60).flatMap { engine.process($0) }

        #expect(engine.count == 0)
        #expect(engine.rejected.first?.faults.contains(.keepUpperArmStill) == true)
        #expect(events.contains(.formFault(.keepUpperArmStill)))
    }

    @Test func liveCueFiresOncePerRep() {
        var engine = makeEngine()
        let events = oneRep(peak: 130, upperArm: 60).flatMap { engine.process($0) }
        #expect(events.filter { $0 == .formFault(.keepUpperArmStill) }.count == 1)
    }

    @Test func partialMovementIsIgnored() {
        var engine = makeEngine()
        let events = oneRep(peak: 70).flatMap { engine.process($0) }

        #expect(engine.count == 0)
        #expect(engine.rejected.isEmpty)
        #expect(events.isEmpty)
    }

    @Test func threeRepsInARow() {
        var engine = makeEngine()
        let poses = oneRep(peak: 120) + oneRep(peak: 125, startingAt: 2) + oneRep(peak: 130, startingAt: 4)
        poses.forEach { _ = engine.process($0) }

        #expect(engine.count == 3)
        #expect(engine.peaks.map { Int($0.rounded()) } == [120, 125, 130])
    }

    @Test func missingJointsAreNotPunished() {
        var engine = makeEngine()
        let pose = Pose(points: [.rightShoulder: .zero], timestamp: 0)
        #expect(engine.process(pose).isEmpty)
        #expect(engine.value == nil)
    }

    /// Seen on device (5/12/26): with the elbow raised in side view, Vision lost the arm on most frames
    /// and a rep built from 2–3 frames counted, its raised elbow hidden in the gaps.
    @Test func repSeenOnTooFewFramesDoesNotCount() {
        var engine = makeEngine()
        let poses = [10.0, 140, 140, 10].enumerated().map { elbowPose(flexion: $1, time: Double($0) * 0.1) }
        let events = poses.flatMap { engine.process($0) }

        #expect(engine.count == 0)
        #expect(engine.rejected.first?.lostTracking == true)
        #expect(engine.rejected.first?.faults.isEmpty == true)
        #expect(events.contains { if case .repRejected = $0 { true } else { false } })
    }

    @Test func repWithALongGapDoesNotCount() {
        var engine = makeEngine()
        // Rising for 0.4 s, then nothing for 0.8 s (arm out of sight), then back down.
        let rise = [10.0, 50, 90, 120, 140].enumerated().map { elbowPose(flexion: $1, time: Double($0) * 0.1) }
        let fall = [120.0, 80, 40, 10].enumerated().map { elbowPose(flexion: $1, time: 1.2 + Double($0) * 0.1) }
        (rise + fall).forEach { _ = engine.process($0) }

        #expect(engine.count == 0)
        #expect(engine.rejected.first?.lostTracking == true)
    }

    /// Same session, later: arm overhead in side view, joints mixed up at low confidence on most frames.
    @Test func repSeenMostlyAtLowConfidenceDoesNotCount() {
        var engine = makeEngine()
        let poses = oneRep(peak: 130).enumerated().map { index, pose in
            var unclear = pose
            let value = index % 4 == 0 ? 0.9 : 0.35
            unclear.confidence = Dictionary(uniqueKeysWithValues: pose.points.keys.map { ($0, value) })
            return unclear
        }
        poses.forEach { _ = engine.process($0) }

        #expect(engine.count == 0)
        #expect(engine.rejected.first?.lostTracking == true)
    }

    @Test func steadyRepIsWellTracked() {
        var engine = makeEngine()
        oneRep(peak: 130).forEach { _ = engine.process($0) }
        #expect(engine.reps.first?.lostTracking == false)
    }

    /// Seen on device (9/12/26): elbow flexion facing the camera, waving the hand counted 31 reps.
    @Test func repDoneStandingTheWrongWayDoesNotCount() {
        var engine = makeEngine()
        engine.viewIssue = .turnSideways
        oneRep(peak: 130).forEach { _ = engine.process($0) }
        #expect(engine.count == 0)
        #expect(engine.rejected.first?.viewIssue == .turnSideways)
    }

    @Test func framingIssuesDoNotRejectReps() {
        var engine = makeEngine()
        engine.viewIssue = .stepBack
        oneRep(peak: 130).forEach { _ = engine.process($0) }
        #expect(engine.count == 1)
        #expect(engine.reps.first?.viewIssue == nil)
    }

    /// Seen on device (9/12/26): a fast arm blurs the wrist, and the guessed wrist read as a bent elbow.
    @Test func formIsNotJudgedOnJointsTheDetectorIsUnsureOf() {
        func raise(wristConfidence: Double) -> RepEngine {
            var engine = RepEngine(definition: ExerciseLibrary.shoulderFlexion, side: .right)
            engine.smoothing = 1
            let up = Array(stride(from: 0.0, through: 150, by: 10))
            for (index, angle) in (up + up.reversed().dropFirst()).enumerated() {
                var pose = elbowPose(flexion: 60, upperArm: angle, time: Double(index) / 24)
                pose.confidence = [.rightShoulder: 0.9, .rightElbow: 0.9, .rightWrist: wristConfidence]
                _ = engine.process(pose)
            }
            return engine
        }
        #expect(raise(wristConfidence: 0.2).count == 1)
        #expect(raise(wristConfidence: 0.9).rejected.first?.faults.contains(.keepElbowStraight) == true)
    }

    @Test func resetStartsOver() {
        var engine = makeEngine()
        oneRep(peak: 130).forEach { _ = engine.process($0) }
        engine.reset()
        #expect(engine.count == 0)
        #expect(engine.best == 0)
        #expect(engine.value == nil)
    }
}

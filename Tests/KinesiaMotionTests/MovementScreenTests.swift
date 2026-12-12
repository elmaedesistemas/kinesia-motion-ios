//
//  MovementScreenTests.swift
//  KinesiaMotionTests
//
//  Created by Deiby Mejia Ruiz on 11/12/26.
//
//  Squat, single-leg squat and lunge: reps counted from the standing posture and scored 0–100.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// Facing the camera. Leg 400 px (hip 500 → knee 700 → ankle 900). `drop` lowers the hips (and the
/// knees half as much), `inward` moves both knees toward the midline, `lean` shifts the shoulders sideways,
/// `rightHipDrop` lowers only the right hip.
private func front(_ t: TimeInterval, drop: Double = 0, inward: Double = 0, lean: Double = 0, rightHipDrop: Double = 0) -> Pose {
    let hipY = 500 + drop, kneeY = 700 + drop / 2
    return Pose(points: [
        .leftShoulder: CGPoint(x: 360 + lean, y: 200 + drop), .rightShoulder: CGPoint(x: 240 + lean, y: 200 + drop),
        .leftHip: CGPoint(x: 360, y: hipY), .rightHip: CGPoint(x: 240, y: hipY + rightHipDrop),
        .leftKnee: CGPoint(x: 360 - inward, y: kneeY), .rightKnee: CGPoint(x: 240 + inward, y: kneeY + rightHipDrop / 2),
        .leftAnkle: CGPoint(x: 360, y: 900), .rightAnkle: CGPoint(x: 240, y: 900),
    ], timestamp: t)
}

/// Side to the camera, left leg forward. `flexion` bends the front knee (thigh tips forward by it).
private func side(_ t: TimeInterval, flexion: Double = 0, lean: Double = 0) -> Pose {
    let a = flexion * .pi / 180
    let hip = CGPoint(x: 300, y: 500 + 200 * (1 - cos(a)))
    let knee = CGPoint(x: hip.x + 200 * sin(a), y: hip.y + 200 * cos(a))
    let ankle = CGPoint(x: knee.x, y: knee.y + 200)
    let l = lean * .pi / 180
    let shoulder = CGPoint(x: hip.x + 200 * sin(l), y: hip.y - 200 * cos(l))
    return Pose(points: [.leftShoulder: shoulder, .leftHip: hip, .leftKnee: knee, .leftAnkle: ankle], timestamp: t)
}

/// 20 frames standing, then `count` reps going down to `peak` and back, at 30 FPS.
private func run(_ test: inout MovementTest, count: Int, pose: (TimeInterval, Double) -> Pose) -> [MovementTest.Event] {
    var events: [MovementTest.Event] = []
    var t = 0.0
    func feed(_ k: Double) { events += test.process(pose(t, k)); t += 1.0 / 30 }
    for _ in 0..<20 { feed(0) }
    for _ in 0..<count {
        for i in 0...12 { feed(Double(i) / 12) }
        for _ in 0..<4 { feed(1) }
        for i in (0...12).reversed() { feed(Double(i) / 12) }
        for _ in 0..<6 { feed(0) }
    }
    return events
}

@Suite("Movement screen")
struct MovementScreenTests {
    @Test func learnsTheStandingPostureFirst() {
        var test = MovementTest(kind: .squat)
        let events = (0..<15).flatMap { test.process(front(Double($0) / 30)) }
        #expect(events == [.ready])
        #expect(test.isReady)
    }

    @Test func deepCleanSquatsScoreHigh() throws {
        var test = MovementTest(kind: .squat)
        let events = run(&test, count: 5) { t, k in front(t, drop: 180 * k) }
        #expect(test.reps.count == 5)
        #expect(test.isFinished)
        guard case .finished(let result) = try #require(events.last) else { Issue.record("not finished"); return }
        #expect(result.score.depth == 100)
        #expect(result.score.alignment == 100)
        #expect(result.score.total >= 95)
    }

    @Test func kneesCavingInLowerTheAlignment() {
        var test = MovementTest(kind: .squat)
        _ = run(&test, count: 5) { t, k in front(t, drop: 180 * k, inward: 50 * k) }
        let score = test.result.score
        #expect(test.reps.allSatisfy { ($0.kneeValgus ?? 0) > 20 })
        #expect(score.alignment == 0)
        #expect(score.total < 80)
    }

    @Test func kneesOutwardAreNotValgus() {
        var test = MovementTest(kind: .squat)
        _ = run(&test, count: 5) { t, k in front(t, drop: 180 * k, inward: -30 * k) }
        #expect(test.reps.allSatisfy { ($0.kneeValgus ?? 1) <= 0 })
        #expect(test.result.score.alignment == 100)
    }

    @Test func shallowMovementsDoNotCount() {
        var test = MovementTest(kind: .squat)
        _ = run(&test, count: 5) { t, k in front(t, drop: 20 * k) }
        #expect(test.reps.isEmpty)
    }

    @Test func trunkLeaningSidewaysLowersTheTrunkScore() {
        var test = MovementTest(kind: .squat)
        _ = run(&test, count: 5) { t, k in front(t, drop: 180 * k, lean: 120 * k) }
        #expect(test.result.score.trunk < 50)
    }

    @Test func singleLegSquatSeesThePelvisDrop() {
        var test = MovementTest(kind: .singleLegSquat, side: .left)
        _ = run(&test, count: 5) { t, k in front(t, drop: 100 * k, rightHipDrop: 30 * k) }
        #expect(test.reps.count == 5)
        #expect(test.reps.allSatisfy { ($0.pelvicDrop ?? 0) > 10 })
        #expect((test.result.score.pelvis ?? 100) < 30)
    }

    @Test func deepUprightLungeScoresHigh() {
        var test = MovementTest(kind: .lunge, side: .left)
        _ = run(&test, count: 5) { t, k in side(t, flexion: 95 * k) }
        let score = test.result.score
        #expect(test.reps.count == 5)
        #expect(score.depth == 100)
        #expect(score.alignment == nil)
        #expect(score.pelvis == nil)
        #expect(score.total >= 95)
    }

    @Test func lungeLeaningForwardLowersTheTrunkScore() {
        var test = MovementTest(kind: .lunge, side: .left)
        _ = run(&test, count: 5) { t, k in side(t, flexion: 95 * k, lean: 40 * k) }
        #expect(test.result.score.trunk == 0)
    }

    @Test func scoringIsLinearBetweenTheMarks() {
        #expect(abs(MovementScoring.points(0.25, full: 0.4, zero: 0.1) - 50) < 0.001)
        #expect(abs(MovementScoring.points(12.5, full: 5, zero: 20) - 50) < 0.001)
        #expect(MovementScoring.points(30, full: 5, zero: 20) == 0)
    }

    @Test func overallAveragesTheTestsAndTheSides() {
        func result(_ kind: MovementTestKind, _ side: BodySide?, _ total: Int) -> MovementTestResult {
            MovementTestResult(kind: kind, side: side, reps: [],
                               score: ScreenScore(depth: total, alignment: nil, pelvis: nil, trunk: total, total: total))
        }
        let results = [result(.squat, nil, 90), result(.singleLegSquat, .left, 80), result(.singleLegSquat, .right, 60),
                       result(.lunge, .left, 70), result(.lunge, .right, 70)]
        #expect(MovementScoring.overall(results) == 77)   // (90 + 70 + 70) / 3
        #expect(MovementScoring.sideGap(results, kind: .singleLegSquat) == 20)
        #expect(MovementScoring.sideGap(results, kind: .squat) == nil)
        #expect(MovementScoring.overall([]) == nil)
    }
}

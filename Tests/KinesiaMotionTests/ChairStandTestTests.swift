//
//  ChairStandTestTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 9/12/26.
//
//  The 30-second chair stand test on synthetic side-view poses.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// The right leg seen from the side (y down): thigh at `thigh`° from vertical, knee bent `knee`°.
/// Seated ≈ thigh 90, knee 90. Standing ≈ 0, 0. The left leg is hidden, as in a real side view.
private func legPose(thigh: Double, knee: Double, time: TimeInterval) -> Pose {
    let r = Double.pi / 180
    let hip = CGPoint(x: 0, y: 300)
    let kneePoint = CGPoint(x: hip.x + 200 * sin(thigh * r), y: hip.y + 200 * cos(thigh * r))
    let shin = thigh - knee
    let ankle = CGPoint(x: kneePoint.x + 200 * sin(shin * r), y: kneePoint.y + 200 * cos(shin * r))
    return Pose(
        points: [.rightHip: hip, .rightKnee: kneePoint, .rightAnkle: ankle],
        timestamp: time,
        confidence: [.rightHip: 0.9, .rightKnee: 0.9, .rightAnkle: 0.9]
    )
}

/// Seated → standing → seated, `seconds` long, at 24 FPS.
private func standCycle(from start: TimeInterval, seconds: Double = 2) -> [Pose] {
    let frames = Int(seconds * 24)
    return (0..<frames).map { i in
        let t = Double(i) / Double(frames)
        // 0 → 1 → 0: seated at the ends, standing in the middle.
        let up = 1 - abs(2 * t - 1)
        return legPose(thigh: 90 * (1 - up), knee: 90 * (1 - up), time: start + Double(i) / 24)
    }
}

private func seated(from start: TimeInterval, seconds: Double) -> [Pose] {
    (0..<Int(seconds * 24)).map { legPose(thigh: 90, knee: 90, time: start + Double($0) / 24) }
}

private func makeTest() -> ChairStandTest {
    var test = ChairStandTest()
    test.smoothing = 1
    return test
}

@Suite struct ChairStandTestTests {
    @Test func becomesReadyOnceSeatedAndStill() {
        var test = makeTest()
        var events: [ChairStandTest.Event] = []
        for pose in seated(from: 0, seconds: 1) { events += test.process(pose) }
        #expect(events == [.ready])
        #expect(test.isReady)
    }

    @Test func doesNotStartUnlessSeated() {
        var test = makeTest()
        _ = test.process(legPose(thigh: 0, knee: 0, time: 0))
        let started = test.start(at: 0)
        #expect(!started)
    }

    @Test func countsEveryFullStandInThirtySeconds() {
        var test = makeTest()
        for pose in seated(from: 0, seconds: 1) { _ = test.process(pose) }
        let started = test.start(at: 1)
        #expect(started)

        var finished: ChairStandResult?
        var time = 1.0
        // 12 stands of 2 s = 24 s, then seated until the end.
        for _ in 0..<12 {
            for pose in standCycle(from: time) {
                for case .finished(let result) in test.process(pose) { finished = result }
            }
            time += 2
        }
        for pose in seated(from: time, seconds: 8) {
            for case .finished(let result) in test.process(pose) { finished = result }
        }

        #expect(finished?.stands == 12)
        #expect(finished?.standTimes.count == 12)
        #expect(finished?.countedHalfStand == false)
        #expect(finished?.isComplete == true)
        #expect((finished?.trackedShare ?? 0) > 0.99)
    }

    @Test func aHalfStandDoesNotCount() {
        var test = makeTest()
        for pose in seated(from: 0, seconds: 1) { _ = test.process(pose) }
        test.start(at: 1)
        // Up to thigh 40°, knee 40°: not standing.
        for (i, angle) in stride(from: 90.0, through: 40, by: -5).enumerated() {
            _ = test.process(legPose(thigh: angle, knee: angle, time: 1 + Double(i) / 24))
        }
        for pose in seated(from: 2, seconds: 1) { _ = test.process(pose) }
        #expect(test.stands == 0)
    }

    @Test func thighUpButKneeBentIsNotStanding() {
        var test = makeTest()
        for pose in seated(from: 0, seconds: 1) { _ = test.process(pose) }
        test.start(at: 1)
        _ = test.process(legPose(thigh: 10, knee: 60, time: 1.5))
        #expect(test.stands == 0)
        #expect(test.posture == .rising)
    }

    @Test func moreThanHalfwayUpAtTheEndCounts() {
        var test = makeTest()
        for pose in seated(from: 0, seconds: 1) { _ = test.process(pose) }
        test.start(at: 1)
        for pose in seated(from: 1, seconds: 29.5) { _ = test.process(pose) }
        // Rising, thigh at 35° when time runs out.
        var result: ChairStandResult?
        for case .finished(let r) in test.process(legPose(thigh: 35, knee: 40, time: 31)) { result = r }
        #expect(result?.stands == 1)
        #expect(result?.countedHalfStand == true)
    }

    @Test func stoppingEarlyReturnsWhatWasCounted() {
        var test = makeTest()
        for pose in seated(from: 0, seconds: 1) { _ = test.process(pose) }
        test.start(at: 1)
        for pose in standCycle(from: 1) { _ = test.process(pose) }
        let result = test.stop(at: 10)
        #expect(result?.stands == 1)
        #expect(result?.isComplete == false)
    }

    @Test func norms() {
        #expect(ChairStandNorms.belowAverageCutoff(age: 72, sex: .female) == 10)
        #expect(ChairStandNorms.belowAverageCutoff(age: 72, sex: .male) == 12)
        #expect(ChairStandNorms.belowAverageCutoff(age: 45, sex: .female) == nil)
        #expect(ChairStandNorms.isBelowAverage(stands: 9, age: 82, sex: .male) == true)
        #expect(ChairStandNorms.isBelowAverage(stands: 10, age: 82, sex: .male) == false)
    }
}

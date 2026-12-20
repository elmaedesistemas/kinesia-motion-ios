//
//  TimedUpAndGoTestTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 20/12/26.
//
//  The Timed Up and Go on synthetic side-view poses: up, out of view, back and seated.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// The right leg seen from the side (y down): thigh at `thigh`° from vertical, knee bent `knee`°.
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

private func empty(_ time: TimeInterval) -> Pose { Pose(points: [:], timestamp: time) }

/// From `from` to `to` (0 = seated, 1 = standing) over `seconds`, at 24 FPS.
private func move(from a: Double, to b: Double, start: TimeInterval, seconds: Double) -> [Pose] {
    let frames = Int(seconds * 24)
    return (0..<frames).map { i in
        let up = a + (b - a) * Double(i) / Double(max(frames - 1, 1))
        return legPose(thigh: 90 * (1 - up), knee: 90 * (1 - up), time: start + Double(i) / 24)
    }
}

private func hold(_ up: Double, start: TimeInterval, seconds: Double) -> [Pose] {
    move(from: up, to: up, start: start, seconds: seconds)
}

private func makeTest() -> TimedUpAndGoTest {
    var test = TimedUpAndGoTest()
    test.smoothing = 1
    return test
}

private func run(_ test: inout TimedUpAndGoTest, _ poses: [Pose]) -> [TimedUpAndGoTest.Event] {
    poses.flatMap { test.process($0) }
}

@Suite struct TimedUpAndGoTestTests {
    @Test func becomesReadyOnceSeatedAndStill() {
        var test = makeTest()
        let events = run(&test, hold(0, start: 0, seconds: 1))
        #expect(events == [.ready])
        #expect(test.isReady)
    }

    @Test func doesNotStartUnlessSeated() {
        var test = makeTest()
        _ = test.process(legPose(thigh: 0, knee: 0, time: 0))
        let started = test.start(at: 0)
        #expect(!started)
    }

    /// Up in 1.5 s, out of view for 6 s, back standing for 1 s, sits in 1 s: about 9.5 s.
    @Test func timesUpWalkAndSitDown() throws {
        var test = makeTest()
        _ = run(&test, hold(0, start: 0, seconds: 1))
        let started = test.start(at: 1)
        #expect(started)

        var events = run(&test, move(from: 0, to: 1, start: 1, seconds: 1.5))
        events += run(&test, (0..<144).map { empty(2.5 + Double($0) / 24) })
        events += run(&test, hold(1, start: 8.5, seconds: 1))
        events += run(&test, move(from: 1, to: 0, start: 9.5, seconds: 1))
        events += run(&test, hold(0, start: 10.5, seconds: 1))

        let stood = events.compactMap { if case .stoodUp(let after) = $0 { after } else { nil } }
        #expect(stood.count == 1)
        #expect(abs(stood[0] - 1.2) < 0.2)
        let result = try #require(events.compactMap { if case .finished(let r) = $0 { r } else { nil } }.first)
        // Seated from about 75% of the way down (thigh ≥ 60°).
        #expect(abs(result.seconds - 9.25) < 0.2)
        #expect(!result.endedByHand)
        #expect(!result.reachedTimeLimit)
        #expect(result.sitSeconds.map { $0 > 0 && $0 < 1.5 } == true)
        #expect(result.trackedShare < 0.6)
        #expect(!result.atFallRisk)
    }

    /// Standing up and sitting right back (under `minimumUp`) is not the end of the test.
    @Test func aQuickSitBackDoesNotFinish() {
        var test = makeTest()
        _ = run(&test, hold(0, start: 0, seconds: 1))
        test.start(at: 1)
        var events = run(&test, move(from: 0, to: 1, start: 1, seconds: 0.5))
        events += run(&test, move(from: 1, to: 0, start: 1.5, seconds: 0.5))
        events += run(&test, hold(0, start: 2, seconds: 2))
        #expect(!events.contains { if case .finished = $0 { true } else { false } })
        #expect(test.isRunning)
    }

    @Test func stoppedByHandKeepsTheTimeSoFar() throws {
        var test = makeTest()
        _ = run(&test, hold(0, start: 0, seconds: 1))
        test.start(at: 1)
        _ = run(&test, move(from: 0, to: 1, start: 1, seconds: 1))
        let stopped = test.stop(at: 14)
        let result = try #require(stopped)
        #expect(result.seconds == 13)
        #expect(result.endedByHand)
        #expect(result.sitSeconds == nil)
        #expect(result.atFallRisk)
    }

    @Test func endsAtTheTimeLimit() throws {
        var test = makeTest()
        test.timeLimit = 5
        _ = run(&test, hold(0, start: 0, seconds: 1))
        test.start(at: 1)
        var events = run(&test, move(from: 0, to: 1, start: 1, seconds: 1))
        events += run(&test, (0..<120).map { empty(2 + Double($0) / 24) })
        events += run(&test, hold(1, start: 7, seconds: 0.5))
        let result = try #require(events.compactMap { if case .finished(let r) = $0 { r } else { nil } }.first)
        #expect(result.seconds == 5)
        #expect(result.reachedTimeLimit)
    }

    @Test func fallRiskCutoffIsTwelveSeconds() {
        #expect(!TimedUpAndGoNorms.isAtFallRisk(seconds: 11.9))
        #expect(TimedUpAndGoNorms.isAtFallRisk(seconds: 12))
    }
}

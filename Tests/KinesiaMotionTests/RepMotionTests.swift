//
//  RepMotionTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 19/12/26.
//
//  The session keeps the best clean rep as body points, and the motion survives a JSON round trip.
//

import Foundation
import Testing
@testable import KinesiaMotion

@MainActor
@Suite("RepMotion")
struct RepMotionTests {
    private func makeSession() -> MotionSession {
        MotionSession(exercise: ExerciseLibrary.elbowFlexion, side: .right, smoothing: 1)
    }

    @Test func keepsTheRepWithTheHighestPeak() async {
        let session = makeSession()
        await session.run(with: RecordedPoseProvider(oneRep(peak: 120) + oneRep(peak: 140, startingAt: 2) + oneRep(peak: 100, startingAt: 4)))

        let motion = try! #require(session.bestMotion)
        #expect(motion.peak == 140)
        #expect(motion.space == .image)
        #expect(motion.times.first == 0)
        #expect(motion.times.count == motion.points.count)
        #expect(motion.values.compactMap { $0 }.max() == 140)
        // Only this rep: it lasts about as long as the rep plus the margin, not the whole recording.
        #expect(motion.duration < 1.5)
    }

    @Test func imagePointsAreInImageHeightsWithYUp() async throws {
        let session = makeSession()
        let poses = oneRep(peak: 90).map { pose -> Pose in
            var p = pose
            p.imageSize = CGSize(width: 500, height: 1000)
            return p
        }
        await session.run(with: RecordedPoseProvider(poses))

        let motion = try #require(session.bestMotion)
        let elbow = try #require(motion.point(.rightElbow, at: 0))
        // The elbow hangs 100 px under the shoulder: 0.1 image heights, downward is negative.
        #expect(abs(elbow.y - -0.1) < 1e-9)
        #expect(motion.point(.leftKnee, at: 0) == nil)
    }

    @Test func worldPointsAreKeptInMeters() async throws {
        let session = makeSession()
        let poses = oneRep(peak: 90).map { pose -> Pose in
            var p = pose
            p.world = [.rightShoulder: SIMD3(0.1, 1.4, 0.02), .rightElbow: SIMD3(0.12, 1.15, 0.03)]
            return p
        }
        await session.run(with: RecordedPoseProvider(poses))

        let motion = try #require(session.bestMotion)
        #expect(motion.space == .world)
        #expect(motion.point(.rightShoulder, at: 0) == SIMD3(0.1, 1.4, 0.02))
    }

    @Test func switchedOffOrResetLeavesNothing() async {
        let session = makeSession()
        session.recordsMotion = false
        await session.run(with: RecordedPoseProvider(oneRep(peak: 120)))
        #expect(session.bestMotion == nil)

        session.recordsMotion = true
        await session.run(with: RecordedPoseProvider(oneRep(peak: 120, startingAt: 2)))
        #expect(session.bestMotion != nil)
        session.reset()
        #expect(session.bestMotion == nil)
    }

    @Test func roundTripsThroughJSON() async throws {
        let session = makeSession()
        await session.run(with: RecordedPoseProvider(oneRep(peak: 120)))
        let motion = try #require(session.bestMotion)

        let data = try motion.encoded()
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["space"] as? String == "image")
        #expect((json["joints"] as? [String])?.first == "nose")
        #expect(try JSONDecoder().decode(RepMotion.self, from: data) == motion)
    }

    @Test func readsAFileWithJointsInAnotherOrder() throws {
        let json = #"{"version":1,"space":"world","peak":90,"joints":["rightElbow","nose"],"t":[0],"value":[null],"points":[[1,2,3,4,5,6]]}"#
        let motion = try JSONDecoder().decode(RepMotion.self, from: Data(json.utf8))
        #expect(motion.point(.rightElbow, at: 0) == SIMD3(1, 2, 3))
        #expect(motion.point(.nose, at: 0) == SIMD3(4, 5, 6))
        #expect(motion.point(.leftHip, at: 0) == nil)
    }
}

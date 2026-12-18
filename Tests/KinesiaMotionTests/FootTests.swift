//
//  FootTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 17/12/26.
//
//  Ankle inversion and eversion lying down, and what goes around RTMPose to find the toes.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// Lying face up, seen from the feet: knees level behind the feet, each forefoot (small toe to big
/// toe, the big toe toward the middle) turned by `inversion` degrees, big toe up when positive.
/// `roll` turns the whole picture, as a phone held crooked.
func solesPose(inversion: Double, roll: Double = 0, time: TimeInterval = 0) -> Pose {
    var points: [Joint: CGPoint] = [:]
    let a = inversion * .pi / 180
    for side in BodySide.allCases {
        // Seen from the feet, the patient's right is on the image's left.
        let x: Double = side == .right ? -80 : 80
        let medial: Double = side == .right ? 1 : -1
        points[.knee(side)] = CGPoint(x: x * 0.8, y: 300)
        points[.ankle(side)] = CGPoint(x: x, y: 470)
        points[.heel(side)] = CGPoint(x: x, y: 500)
        let center = CGPoint(x: x, y: 440)
        let dx = 22 * cos(a) * medial, dy = -22 * sin(a)
        points[.bigToe(side)] = CGPoint(x: center.x + dx, y: center.y + dy)
        points[.smallToe(side)] = CGPoint(x: center.x - dx, y: center.y - dy)
    }
    let r = roll * .pi / 180
    let turned = points.mapValues { p in
        CGPoint(x: p.x * cos(r) - p.y * sin(r), y: p.x * sin(r) + p.y * cos(r))
    }
    return Pose(points: turned, timestamp: time)
}

@Suite("Foot")
struct FootTests {
    @Test(arguments: [0.0, 12, 35, -10])
    func inversionReadsTheForefootAgainstTheKnees(angle: Double) {
        for side in BodySide.allCases {
            for roll in [0.0, 15, -20] {
                let pose = solesPose(inversion: angle, roll: roll)
                #expect(isClose(ExerciseLibrary.ankleInversionLying.primary.value(in: pose, side: side), angle))
                #expect(isClose(ExerciseLibrary.ankleEversionLying.primary.value(in: pose, side: side), -angle))
            }
        }
    }

    @MainActor @Test func inversionCountsReps() {
        let session = MotionSession(exercise: ExerciseLibrary.ankleInversionLying, side: .left)
        let trip = Array(repeating: 0.0, count: 12) + Array(repeating: 30.0, count: 20) + Array(repeating: 0.0, count: 12)
        for (index, value) in (trip + trip).enumerated() {
            _ = session.process(solesPose(inversion: value, time: Double(index) / 24))
        }
        #expect(session.snapshot.repCount == 2)
        #expect(abs(session.snapshot.best - 30) < 0.5)
    }

    @Test func needsBothToesAndKnees() {
        var pose = solesPose(inversion: 20)
        pose.points[.rightSmallToe] = nil
        #expect(ExerciseLibrary.ankleInversionLying.primary.value(in: pose, side: .right) == nil)
        #expect(ExerciseLibrary.ankleInversionLying.primary.value(in: pose, side: .left) != nil)
        pose.points[.rightKnee] = nil
        #expect(ExerciseLibrary.ankleInversionLying.primary.value(in: pose, side: .left) == nil)
    }

    @Test func onlyTheForefootExercisesNeedTheFootDetector() {
        let needing = ExerciseLibrary.all.filter(\.needsFootDetector).map(\.id)
        #expect(needing == ["ankle.inversion.lying", "ankle.eversion.lying"])
    }

    @Test func readsAHandWrittenInversion() throws {
        let json = #"[{"id":"ankle.inversion.lying","region":"ankle","view":"front","kind":{"reps":{"low":5,"high":12}},"primary":{"lift":{"from":"smallToe","to":"bigToe","level":"knee","levelTo":"opposite.knee"}},"rules":[],"defaultTarget":35}]"#
        #expect(try ExerciseLibrary.decode(from: Data(json.utf8)).first == ExerciseLibrary.ankleInversionLying)
    }

    // MARK: - RTMPose

    @Test func cropHasTheInputsShape() {
        let wide = RTMPoseFoot.Crop(around: CGRect(x: 0, y: 0, width: 400, height: 100))
        #expect(abs(wide.rect.width - 500) < 0.001)
        #expect(abs(wide.rect.height - 500 / 0.75) < 0.001)
        #expect(abs(wide.rect.midX - 200) < 0.001 && abs(wide.rect.midY - 50) < 0.001)
        let tall = RTMPoseFoot.Crop(around: CGRect(x: 10, y: 10, width: 60, height: 400), padding: 1)
        #expect(abs(tall.rect.width - 300) < 0.001 && abs(tall.rect.height - 400) < 0.001)
        #expect(tall.imagePoint(x: 0, y: 0) == CGPoint(x: tall.rect.minX, y: tall.rect.minY))
        let corner = tall.imagePoint(x: 192, y: 256)
        #expect(abs(corner.x - tall.rect.maxX) < 0.001 && abs(corner.y - tall.rect.maxY) < 0.001)
    }

    @Test func decodesTheStrongestBins() {
        var x = [Float](repeating: 0, count: 26 * 384), y = [Float](repeating: 0, count: 26 * 512)
        x[21 * 384 + 100] = 0.9
        y[21 * 512 + 301] = 0.6
        let points = RTMPoseFoot.decode(simccX: x, simccY: y)
        #expect(points.count == 26)
        #expect(points[21] == RTMPoseFoot.Keypoint(x: 50, y: 150.5, score: Double(Float(0.6))))
        #expect(RTMPoseFoot.decode(simccX: [1, 2], simccY: [3]).isEmpty)
    }

    @Test func addsOnlySureToesOnTheRightFoot() {
        let crop = RTMPoseFoot.Crop(around: CGRect(x: 0, y: 0, width: 192, height: 256), padding: 1)
        var keypoints = Array(repeating: RTMPoseFoot.Keypoint(x: 0, y: 0, score: 0), count: 26)
        keypoints[20] = .init(x: 10, y: 20, score: 0.8) // left big toe
        keypoints[23] = .init(x: 30, y: 40, score: 0.1) // right small toe, unsure
        let pose = RTMPoseFoot.adding(keypoints, seenIn: crop, to: standingPose())
        #expect(pose[.leftBigToe] == CGPoint(x: 10, y: 20))
        #expect(pose.confidence[.leftBigToe] == 0.8)
        #expect(pose[.rightSmallToe] == nil)
        #expect(pose[.leftKnee] != nil)
        let mirrored = RTMPoseFoot.adding(keypoints, seenIn: crop, to: standingPose(), mirrored: true)
        #expect(mirrored[.rightBigToe] == CGPoint(x: 10, y: 20) && mirrored[.leftBigToe] == nil)
    }

    @Test func legBoxCoversTheLowerLegs() throws {
        let box = try #require(RTMPoseFoot.legBox(in: standingPose()))
        for joint in [Joint.leftKnee, .rightKnee, .leftToe, .rightHeel] {
            #expect(box.contains(standingPose()[joint]!))
        }
        var pose = standingPose()
        pose.points[.leftKnee] = nil
        pose.points[.rightKnee] = nil
        #expect(RTMPoseFoot.legBox(in: pose) == nil)
    }
}

//
//  FaceEngineTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 5/12/26.
//
//  Facial movements: rest, symmetry per side, head turns and point-based measures.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// A face looking at the camera, 200 px between the outer eye corners. The patient's left is on
/// the image's right (an un-mirrored view). `turn` slides the nose sideways (eye spans),
/// `tilt` lifts the left eye corner (pixels), `nostrilLift` raises both nostrils (pixels),
/// `cornerIn` moves each mouth corner toward the image center (pixels, negative = outward).
private func face(_ time: TimeInterval, blendshapes: [String: Double] = [:],
                  turn: Double = 0, tilt: CGFloat = 0, nostrilLift: (left: CGFloat, right: CGFloat) = (0, 0),
                  cornerIn: (left: CGFloat, right: CGFloat) = (0, 0), hand: Bool = false) -> FaceFrame {
    FaceFrame(points: [
        FaceLandmark.leftEyeOuter: CGPoint(x: 300, y: 300 - tilt),
        FaceLandmark.rightEyeOuter: CGPoint(x: 100, y: 300),
        FaceLandmark.leftEyeInner: CGPoint(x: 240, y: 300),
        FaceLandmark.rightEyeInner: CGPoint(x: 160, y: 300),
        FaceLandmark.noseTip: CGPoint(x: 200 + turn * 200, y: 380),
        FaceLandmark.leftNostril: CGPoint(x: 225, y: 400 - nostrilLift.left),
        FaceLandmark.rightNostril: CGPoint(x: 175, y: 400 - nostrilLift.right),
        FaceLandmark.upperLip: CGPoint(x: 200, y: 440),
        FaceLandmark.leftMouthCorner: CGPoint(x: 250 - cornerIn.left, y: 450),
        FaceLandmark.rightMouthCorner: CGPoint(x: 150 + cornerIn.right, y: 450),
    ], blendshapes: blendshapes, timestamp: time, isHandOverFace: hand)
}

private func smile(_ time: TimeInterval, left: Double, right: Double, turn: Double = 0, hand: Bool = false) -> FaceFrame {
    face(time, blendshapes: ["mouthSmileLeft": left, "mouthSmileRight": right], turn: turn, hand: hand)
}

/// 1 s of rest, then a smile that rises to (left, right) and comes back, at 30 FPS.
private func restThenSmile(left: Double, right: Double, restLevel: (Double, Double) = (0.02, 0.02)) -> [FaceFrame] {
    var frames = (0..<30).map { smile(Double($0) / 30, left: restLevel.0, right: restLevel.1) }
    let shape: [Double] = [0, 0.3, 0.6, 0.9, 1, 1, 1, 1, 0.9, 0.6, 0.3, 0]
    for (i, k) in shape.enumerated() {
        frames.append(smile(1 + Double(i) / 30, left: restLevel.0 + k * left, right: restLevel.1 + k * right))
    }
    return frames
}

@Suite("FaceEngine")
struct FaceEngineTests {
    @Test func learnsTheRestFirst() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        let events = (0..<20).flatMap { engine.process(smile(Double($0) / 30, left: 0.02, right: 0.02)) }
        #expect(events.contains(.restReady))
        #expect(engine.isRestReady)
    }

    @Test func symmetricSmileIsAbout100() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        restThenSmile(left: 0.8, right: 0.78).forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(rep.symmetry > 95)
        #expect(rep.weaker == nil)
    }

    @Test func oneSidedSmileShowsTheWeakerSide() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        restThenSmile(left: 0.2, right: 0.6).forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(abs(rep.symmetry - 33.3) < 1)
        #expect(rep.weaker == .left)
    }

    /// Seen on device: one eye's blink coefficient sat higher at rest. Rest cancels that out.
    @Test func restingBiasDoesNotCountAsAsymmetry() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        restThenSmile(left: 0.6, right: 0.6, restLevel: (0.25, 0.05)).forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(rep.symmetry > 95)
    }

    @Test func smallMovementsDoNotCount() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        restThenSmile(left: 0.25, right: 0.25).forEach { _ = engine.process($0) }
        #expect(engine.reps.isEmpty)
    }

    /// Seen on device: turning the head faked a large asymmetry. Turned frames are skipped.
    @Test func turnedHeadIsSkipped() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        (0..<30).forEach { _ = engine.process(smile(Double($0) / 30, left: 0.02, right: 0.02)) }
        var events: [FaceEvent] = []
        for i in 0..<12 {
            events += engine.process(smile(1 + Double(i) / 30, left: i < 8 ? 0.8 : 0.02, right: 0.1, turn: 0.3))
        }
        #expect(events.contains(.headTurnChanged(true)))
        #expect(engine.reps.isEmpty)
        #expect(engine.current == nil)
    }

    @Test func tiltedHeadIsSkipped() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        let events = engine.process(face(0, blendshapes: ["mouthSmileLeft": 0, "mouthSmileRight": 0], tilt: 40))
        #expect(events.contains(.headTurnChanged(true)))
    }

    @Test func faceLeavingIsReported() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        _ = engine.process(smile(0, left: 0, right: 0))
        let events = engine.process(FaceFrame(points: [:], timestamp: 0.1))
        #expect(events.contains(.faceVisibilityChanged(false)))
    }

    /// The nose coefficient stays near 0 on MediaPipe, so the nose is read from the points.
    @Test func noseWrinkleFromPoints() throws {
        var engine = FaceEngine(movement: FaceLibrary.noseWrinkle)
        (0..<30).forEach { _ = engine.process(face(Double($0) / 30)) }
        // The left nostril rises 12 px toward the eye (0.06 eye spans closer), the right only 3 px.
        let lifts: [CGFloat] = [0, 4, 8, 12, 12, 12, 12, 8, 4, 0]
        for (i, lift) in lifts.enumerated() {
            _ = engine.process(face(1 + Double(i) / 30, nostrilLift: (lift, lift / 4)))
        }
        let rep = try #require(engine.reps.first)
        #expect(rep.weaker == .right)
        #expect(rep.symmetry < 40)
    }

    /// Seen on a patient with a left palsy (5/12/26): puckering, the healthy right corner moves in and
    /// pushes the lips across, so the weak left corner moves out. Against the lip center the left
    /// looked like it moved more; against the midline it's the weaker side.
    @Test func puckerAgainstTheMidline() throws {
        var engine = FaceEngine(movement: FaceLibrary.lipPucker)
        (0..<30).forEach { _ = engine.process(face(Double($0) / 30)) }
        let moves: [CGFloat] = [0, 4, 8, 12, 14, 14, 14, 12, 8, 4, 0]
        for (i, k) in moves.enumerated() {
            _ = engine.process(face(1 + Double(i) / 30, cornerIn: (-k / 2, k)))
        }
        let rep = try #require(engine.reps.first)
        #expect(rep.weaker == .left)
        #expect(rep.symmetry < 10)
    }

    @Test func handOverFaceMarksTheRepAssisted() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        (0..<30).forEach { _ = engine.process(smile(Double($0) / 30, left: 0.02, right: 0.02)) }
        var events: [FaceEvent] = []
        let shape: [Double] = [0, 0.3, 0.6, 0.9, 1, 1, 0.9, 0.6, 0.3, 0]
        for (i, k) in shape.enumerated() {
            events += engine.process(smile(1 + Double(i) / 30, left: 0.02 + 0.6 * k, right: 0.02 + 0.8 * k, hand: i == 4))
        }
        #expect(events.contains(.handOverFaceChanged(true)))
        let rep = try #require(engine.reps.first)
        #expect(rep.assisted)
        #expect(engine.averageSymmetry == nil)
    }

    /// Seen with a mirrored recording (5/12/26): left and right came out swapped until flipped.
    @Test func swappingSidesForAMirrorImage() throws {
        let frame = face(0, blendshapes: ["mouthSmileLeft": 0.8, "mouthSmileRight": 0.1, "jawOpen": 0.3])
        let swapped = frame.swappingSides()
        #expect(swapped.blendshapes["mouthSmileRight"] == 0.8)
        #expect(swapped.blendshapes["mouthSmileLeft"] == 0.1)
        #expect(swapped.blendshapes["jawOpen"] == 0.3)
        #expect(swapped[FaceLandmark.rightEyeOuter] == frame[FaceLandmark.leftEyeOuter])
        #expect(swapped[FaceLandmark.noseTip] == frame[FaceLandmark.noseTip])
    }

    /// The sheet's movements read from per-side coefficients: a weak left side shows up in each.
    @Test(arguments: [FaceLibrary.browDown, FaceLibrary.upperLipRaise, FaceLibrary.closedSmile,
                      FaceLibrary.lowerLipDown, FaceLibrary.pout, FaceLibrary.lipPress])
    func sheetMovementsShowTheWeakerSide(movement: FaceMovement) throws {
        guard case let .blendshape(leftName, rightName) = movement.signal else {
            Issue.record("\(movement.id) isn't read from coefficients"); return
        }
        var engine = FaceEngine(movement: movement)
        var frames = (0..<30).map { face(Double($0) / 30, blendshapes: [leftName: 0.02, rightName: 0.02]) }
        let shape: [Double] = [0, 0.3, 0.6, 0.9, 1, 1, 1, 1, 0.9, 0.6, 0.3, 0]
        for (i, k) in shape.enumerated() {
            frames.append(face(1 + Double(i) / 30, blendshapes: [leftName: 0.02 + k * 0.2, rightName: 0.02 + k * 0.6]))
        }
        frames.forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(abs(rep.symmetry - 33.3) < 1)
        #expect(rep.weaker == .left)
    }

    // MARK: - Counted side (rehab exercises)

    /// Training the left side: the right side smiling alone doesn't count.
    @Test func countedSideIgnoresTheOtherSide() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        engine.countedSide = .left
        restThenSmile(left: 0.2, right: 0.6).forEach { _ = engine.process($0) }
        #expect(engine.reps.isEmpty)
    }

    @Test func countedSideCountsItsOwnMovement() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        engine.countedSide = .left
        restThenSmile(left: 0.6, right: 0.2).forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(rep.weaker == .right)
    }

    @Test func withoutCountedSideEitherSideCounts() {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        restThenSmile(left: 0.2, right: 0.6).forEach { _ = engine.process($0) }
        #expect(engine.reps.count == 1)
    }

    @Test func libraryIdsAreUnique() {
        let ids = FaceLibrary.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(FaceLibrary.movement(id: "face.smile") == FaceLibrary.smile)
        #expect(FaceLibrary.all.count == 11)
    }

    // MARK: - Guided attempts (symmetry test)

    /// A guided engine that just learned its rest (20 frames): the first attempt starts on the next frame.
    private func guided() -> FaceEngine {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        engine.guide = FaceGuide(move: 1, relax: 0.5)
        (0..<20).forEach { _ = engine.process(smile(Double($0) / 30, left: 0.02, right: 0.02)) }
        return engine
    }

    /// One attempt from `start`, 1 s long, rising to (left, right) and back.
    private func attempt(_ engine: inout FaceEngine, from start: TimeInterval, left: Double, right: Double) -> [FaceEvent] {
        (0...31).flatMap { i -> [FaceEvent] in
            let k = sin(Double(i) / 31 * .pi)
            return engine.process(smile(start + Double(i) / 30, left: 0.02 + k * left, right: 0.02 + k * right))
        }
    }

    @Test func guidedAttemptMeasuresASmallMovement() throws {
        var engine = guided()
        // Well under `high` (0.3 for the smile): counting by thresholds would drop it.
        let events = attempt(&engine, from: 1, left: 0.08, right: 0.16)
        #expect(events.first == .attemptStarted)
        let rep = try #require(engine.reps.first)
        #expect(!rep.isStill)
        #expect(rep.weaker == .left)
        #expect(abs(rep.symmetry - 50) < 5)
    }

    @Test func guidedWeakSideThatDoesNotMoveIsZero() throws {
        var engine = guided()
        _ = attempt(&engine, from: 1, left: -0.01, right: 0.4)
        let rep = try #require(engine.reps.first)
        #expect(rep.symmetry == 0)
        #expect(rep.left < 0.001)
        #expect(rep.weaker == .left)
        #expect(engine.averageSymmetry == 0)
    }

    @Test func guidedAttemptWithoutMovementIsStill() throws {
        var engine = guided()
        _ = attempt(&engine, from: 1, left: -0.02, right: 0.01)
        let rep = try #require(engine.reps.first)
        #expect(rep.isStill)
        // Each side's largest change: the left only went below its rest, so it stays at about 0.
        #expect(abs(rep.left) < 0.001)
        #expect(rep.weaker == nil)
        #expect(engine.averageSymmetry == nil)
    }

    @Test func guidedAttemptsFollowTheClock() {
        var engine = guided()
        _ = attempt(&engine, from: 1, left: 0.3, right: 0.3)
        // Relaxing: no attempt starts before `relax` is over.
        let early = engine.process(smile(2.2, left: 0.02, right: 0.02))
        #expect(!early.contains(.attemptStarted))
        let next = attempt(&engine, from: 2.6, left: 0.3, right: 0.3)
        #expect(next.first == .attemptStarted)
        #expect(engine.reps.count == 2)
    }

    @Test func guidedAttemptWithTheHeadTurnedIsDoneAgain() {
        var engine = guided()
        var events = engine.process(smile(1, left: 0.02, right: 0.02))
        events += (1...30).flatMap { engine.process(smile(1 + Double($0) / 30, left: 0.3, right: 0.3, turn: 0.3)) }
        events += engine.process(smile(2.1, left: 0.02, right: 0.02))
        #expect(events.contains(.attemptStarted))
        #expect(engine.reps.isEmpty)
    }
}

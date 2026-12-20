//
//  FaceSynkinesisTests.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 20/12/26.
//
//  Synkinesis (eye closing with the mouth, mouth pulling with the eyes) and how far each eye closes.
//

import CoreGraphics
import Foundation
import Testing
@testable import KinesiaMotion

/// A face looking at the camera, 200 px between the outer eye corners, with eye lids: each eye is 60 px
/// wide and 18 px open at rest. `close` shuts each eye by a share of that (1 = lids touch),
/// `cornerUp` lifts each mouth corner (pixels). The patient's left is on the image's right.
private func face(_ time: TimeInterval, blendshapes: [String: Double],
                  close: (left: Double, right: Double) = (0, 0),
                  cornerUp: (left: CGFloat, right: CGFloat) = (0, 0), hand: Bool = false) -> FaceFrame {
    let gapLeft = CGFloat(9 * (1 - close.left)), gapRight = CGFloat(9 * (1 - close.right))
    return FaceFrame(points: [
        FaceLandmark.leftEyeOuter: CGPoint(x: 300, y: 300),
        FaceLandmark.rightEyeOuter: CGPoint(x: 100, y: 300),
        FaceLandmark.leftEyeInner: CGPoint(x: 240, y: 300),
        FaceLandmark.rightEyeInner: CGPoint(x: 160, y: 300),
        FaceLandmark.leftEyeTop: CGPoint(x: 270, y: 300 - gapLeft),
        FaceLandmark.leftEyeBottom: CGPoint(x: 270, y: 300 + gapLeft),
        FaceLandmark.rightEyeTop: CGPoint(x: 130, y: 300 - gapRight),
        FaceLandmark.rightEyeBottom: CGPoint(x: 130, y: 300 + gapRight),
        FaceLandmark.noseTip: CGPoint(x: 200, y: 380),
        FaceLandmark.leftNostril: CGPoint(x: 225, y: 400),
        FaceLandmark.rightNostril: CGPoint(x: 175, y: 400),
        FaceLandmark.upperLip: CGPoint(x: 200, y: 440),
        FaceLandmark.leftMouthCorner: CGPoint(x: 250, y: 450 - cornerUp.left),
        FaceLandmark.rightMouthCorner: CGPoint(x: 150, y: 450 - cornerUp.right),
    ], blendshapes: blendshapes, timestamp: time, isHandOverFace: hand)
}

private let shape: [Double] = [0, 0.3, 0.6, 0.9, 1, 1, 1, 1, 0.9, 0.6, 0.3, 0]

/// 1 s of rest, then a smile of (left, right) while each eye closes by `close` (scaled with the smile).
/// `blinkAt`: one frame where both eyes shut, at that index of the smile.
private func smile(left: Double, right: Double, close: (Double, Double), blinkAt: Int? = nil,
                   start: TimeInterval = 0, rest: Bool = true) -> [FaceFrame] {
    var frames = rest ? (0..<30).map {
        face(start + Double($0) / 30, blendshapes: ["mouthSmileLeft": 0.02, "mouthSmileRight": 0.02])
    } : []
    let begin = start + (rest ? 1 : 0)
    for (i, k) in shape.enumerated() {
        let blink = i == blinkAt
        frames.append(face(begin + Double(i) / 30,
                           blendshapes: ["mouthSmileLeft": 0.02 + k * left, "mouthSmileRight": 0.02 + k * right],
                           close: blink ? (1, 1) : (k * close.0, k * close.1)))
    }
    return frames
}

@Suite("Synkinesis and eye closure")
struct FaceSynkinesisTests {
    @Test func smileWatchesTheEyeAndEyeClosureTheMouth() {
        #expect(FaceLibrary.smile.watches == .eye)
        #expect(FaceLibrary.lipPucker.watches == .eye)
        #expect(FaceLibrary.noseWrinkle.watches == .eye)
        #expect(FaceLibrary.eyeClosure.watches == .mouth)
        #expect(FaceLibrary.browRaise.watches == .mouth)
    }

    /// Synkinesis: the weak side smiles less, but its eye closes while smiling.
    @Test func weakEyeClosingWhileSmilingIsGraded() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        smile(left: 0.3, right: 0.6, close: (0.25, 0)).forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        let synkinesis = try #require(rep.synkinesis)
        #expect(rep.weaker == .left)
        #expect(synkinesis.region == .eye)
        #expect(abs(synkinesis.left - 0.25) < 0.02)
        #expect(synkinesis.side == .left)
        #expect(synkinesis.grade == 2)
        #expect(rep.eyeClosure == nil)
    }

    /// A fresh palsy: the healthy side's eye narrows with its own strong smile. That's normal.
    @Test func healthyEyeNarrowingWithItsSmileIsNotSynkinesis() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        smile(left: 0.1, right: 0.7, close: (0, 0.3)).forEach { _ = engine.process($0) }
        let synkinesis = try #require(engine.reps.first?.synkinesis)
        #expect(synkinesis.grade == 0)
        #expect(synkinesis.side == nil)
    }

    @Test func aBlinkDuringTheSmileDoesNotCount() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        smile(left: 0.6, right: 0.6, close: (0, 0), blinkAt: 5).forEach { _ = engine.process($0) }
        let synkinesis = try #require(engine.reps.first?.synkinesis)
        #expect(synkinesis.grade == 0)
    }

    /// Guided eye closure: the left eye closes 60%, the right all the way, and the left mouth corner pulls up.
    @Test func eyeClosureMeasuresEachEyeAndTheMouth() throws {
        var engine = FaceEngine(movement: FaceLibrary.eyeClosure)
        engine.guide = FaceGuide(move: 1, relax: 0.5)
        var frames = (0..<20).map {
            face(Double($0) / 30, blendshapes: ["eyeBlinkLeft": 0.05, "eyeBlinkRight": 0.05])
        }
        for i in 0..<36 {
            let k = min(1, Double(i) / 6)
            frames.append(face(20.0 / 30 + Double(i) / 30,
                               blendshapes: ["eyeBlinkLeft": 0.05 + 0.5 * k, "eyeBlinkRight": 0.05 + 0.9 * k],
                               close: (0.6 * k, 1 * k), cornerUp: (8 * CGFloat(k), 0)))
        }
        frames.forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        let closure = try #require(rep.eyeClosure)
        #expect(abs(closure.left - 60) < 2)
        #expect(closure.right > 98)
        #expect(closure.incomplete == .left)
        let synkinesis = try #require(rep.synkinesis)
        #expect(synkinesis.region == .mouth)
        #expect(abs(synkinesis.left - 0.04) < 0.003)
        #expect(synkinesis.side == .left)
        #expect(synkinesis.grade == 2)
    }

    @Test func summaryTakesTheMedianAndLeavesAssistedOut() throws {
        func rep(_ grade: Int, left: Double, assisted: Bool = false) -> FaceRep {
            FaceRep(left: 0.3, right: 0.6, symmetry: 50, weaker: .left, duration: 1, assisted: assisted,
                    synkinesis: FaceSynkinesis(region: .eye, left: left, right: 0, side: grade > 0 ? .left : nil,
                                               grade: grade),
                    eyeClosure: nil)
        }
        let summary = try #require(FaceSynkinesis.summary(of: [rep(0, left: 0.05), rep(2, left: 0.25),
                                                               rep(3, left: 0.4), rep(3, left: 0.5, assisted: true)]))
        #expect(summary.grade == 2)
        #expect(summary.side == .left)
        #expect(abs(summary.left - 0.25) < 0.001)
        #expect(FaceSynkinesis.summary(of: [rep(1, left: 0.1, assisted: true)]) == nil)

        let eyes = try #require(FaceEyeClosure.summary(of: [
            FaceRep(left: 0, right: 0, symmetry: 0, weaker: nil, duration: 1, eyeClosure: FaceEyeClosure(left: 70, right: 95)),
            FaceRep(left: 0, right: 0, symmetry: 0, weaker: nil, duration: 1, eyeClosure: FaceEyeClosure(left: 90, right: 96)),
            FaceRep(left: 0, right: 0, symmetry: 0, weaker: nil, duration: 1, eyeClosure: FaceEyeClosure(left: 72, right: 94)),
        ]))
        #expect(eyes.left == 72)
        #expect(eyes.incomplete == .left)
    }

    @Test func withoutEyeLidsThereIsNothingToRead() throws {
        var engine = FaceEngine(movement: FaceLibrary.smile)
        smile(left: 0.6, right: 0.6, close: (0, 0)).map { frame -> FaceFrame in
            var bare = frame
            for index in [FaceLandmark.leftEyeTop, FaceLandmark.leftEyeBottom, FaceLandmark.rightEyeTop,
                          FaceLandmark.rightEyeBottom] { bare.points[index] = nil }
            return bare
        }.forEach { _ = engine.process($0) }
        let rep = try #require(engine.reps.first)
        #expect(rep.synkinesis == nil)
    }
}

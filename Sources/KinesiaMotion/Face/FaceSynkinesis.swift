//
//  FaceSynkinesis.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 20/12/26.
//
//  Synkinesis (a part of the face moving along with another, unwanted) and how far each eye closes.
//

import CoreGraphics
import Foundation

/// The part of the face watched for movement that wasn't asked for.
public enum FaceRegion: String, Sendable, Hashable, Codable {
    /// The eye narrows or closes (oral-ocular synkinesis: the eye closes when smiling or puckering).
    case eye
    /// The mouth corner moves (ocular-oral synkinesis: the mouth pulls when closing the eyes or moving the brows).
    case mouth
}

extension FaceMovement {
    /// Where synkinesis shows during this movement: the mouth for the brow and eye movements, the eye
    /// for the nose and mouth ones, as the Sunnybrook scale grades it.
    public var watches: FaceRegion {
        switch id {
        case FaceLibrary.browRaise.id, FaceLibrary.browDown.id, FaceLibrary.eyeClosure.id: .mouth
        default: .eye
        }
    }
}

/// Movement of the watched region during one rep or attempt, per side.
///
/// - Eye: how much of the rest opening closed, 0...1 (0.3 = the eye closed 30%).
/// - Mouth: how far the mouth corner moved from rest, in eye spans.
///
/// Both are read while the movement is near its peak (the median of those frames, so a blink doesn't
/// count). Only the side that didn't move more in the movement itself is graded: in a fresh palsy the
/// healthy side's eye narrows with its own strong smile, which is normal; in synkinesis the weak side's
/// eye closes while its smile stays small.
public struct FaceSynkinesis: Sendable, Equatable, Codable {
    public let region: FaceRegion
    public let left: Double
    public let right: Double
    /// The side with the unwanted movement, nil when none.
    public let side: BodySide?
    /// 0 none, 1 mild, 2 moderate, 3 severe, as the Sunnybrook synkinesis grades. Provisional cutoffs.
    public let grade: Int

    public init(region: FaceRegion, left: Double, right: Double, side: BodySide?, grade: Int) {
        self.region = region
        self.left = left
        self.right = right
        self.side = side
        self.grade = grade
    }

    /// How much more the graded side moved than the other, where grades 1, 2 and 3 start. Provisional:
    /// above the point noise (~0.007 eye spans, 5/12/26) and the blink noise; not yet checked with a physio.
    public static func cutoffs(for region: FaceRegion) -> [Double] {
        switch region {
        case .eye: [0.1, 0.2, 0.35]
        case .mouth: [0.015, 0.03, 0.06]
        }
    }

    /// Grades one rep. `weaker` is the side that moved less in the movement itself (nil = both alike).
    public static func grade(region: FaceRegion, left: Double, right: Double, weaker: BodySide?) -> FaceSynkinesis {
        let side: BodySide = left >= right ? .left : .right
        let excess = abs(left - right)
        // The side that moved more in the movement can't be graded (see above).
        let allowed = weaker == nil || weaker == side
        let grade = allowed ? cutoffs(for: region).filter { excess >= $0 }.count : 0
        return FaceSynkinesis(region: region, left: left, right: right, side: grade > 0 ? side : nil, grade: grade)
    }

    /// One value for a movement from its reps (assisted ones left out): the median of each side and of
    /// the grades, so one odd attempt doesn't decide it. nil without reps that measured it.
    public static func summary(of reps: [FaceRep]) -> FaceSynkinesis? {
        let measured = reps.filter { !$0.assisted }.compactMap(\.synkinesis)
        guard let first = measured.first, let left = measured.map(\.left).median,
              let right = measured.map(\.right).median,
              let grade = measured.map({ Double($0.grade) }).median else { return nil }
        let graded = Int(grade.rounded(.down))
        let sides = measured.compactMap(\.side)
        let lefts = sides.filter { $0 == .left }.count
        let side: BodySide? = graded == 0 || sides.isEmpty ? nil : (lefts * 2 >= sides.count ? .left : .right)
        return FaceSynkinesis(region: first.region, left: left, right: right, side: side, grade: graded)
    }
}

/// How far each eye closed when asked to close them (`FaceLibrary.eyeClosure`).
///
/// In facial palsy the weak eye may not close all the way (lagophthalmos): the cornea dries and the
/// physio needs to know. Each side is the share of its rest opening that closed, 0...100, read near the
/// movement's peak. Closed points never quite touch on the detector, so the healthy eye is the yardstick:
/// a side is incomplete when it closed `incompleteGap` points less than the other.
public struct FaceEyeClosure: Sendable, Equatable, Codable {
    public let left: Double
    public let right: Double
    /// The eye that doesn't close all the way, nil when both close alike.
    public let incomplete: BodySide?

    /// Points less than the other eye from which a side counts as not closing. Provisional.
    public static let incompleteGap = 15.0

    public init(left: Double, right: Double) {
        self.left = left
        self.right = right
        incomplete = abs(left - right) < Self.incompleteGap ? nil : (left < right ? .left : .right)
    }

    /// The median of each side over the reps (assisted ones left out), nil without reps that measured it.
    public static func summary(of reps: [FaceRep]) -> FaceEyeClosure? {
        let measured = reps.filter { !$0.assisted }.compactMap(\.eyeClosure)
        guard let left = measured.map(\.left).median, let right = measured.map(\.right).median else { return nil }
        return FaceEyeClosure(left: left, right: right)
    }
}

/// What the face does outside the movement being measured, on one frame.
struct FaceExtras: Equatable {
    /// Eye opening (lid to lid over the eye's width) per side.
    var openLeft: Double
    var openRight: Double
    /// Mouth corners in the face's own axes (eye spans): head roll and distance cancel out.
    var cornerLeft: CGPoint
    var cornerRight: CGPoint

    static func read(_ frame: FaceFrame) -> FaceExtras? {
        guard let axes = Face.axes(in: frame),
              let openLeft = opening(frame, top: FaceLandmark.leftEyeTop, bottom: FaceLandmark.leftEyeBottom,
                                     inner: FaceLandmark.leftEyeInner, outer: FaceLandmark.leftEyeOuter),
              let openRight = opening(frame, top: FaceLandmark.rightEyeTop, bottom: FaceLandmark.rightEyeBottom,
                                      inner: FaceLandmark.rightEyeInner, outer: FaceLandmark.rightEyeOuter),
              let left = frame[FaceLandmark.leftMouthCorner], let right = frame[FaceLandmark.rightMouthCorner]
        else { return nil }
        return FaceExtras(openLeft: openLeft, openRight: openRight,
                          cornerLeft: CGPoint(x: axes.across(left), y: axes.down(left)),
                          cornerRight: CGPoint(x: axes.across(right), y: axes.down(right)))
    }

    private static func opening(_ frame: FaceFrame, top: Int, bottom: Int, inner: Int, outer: Int) -> Double? {
        guard let t = frame[top], let b = frame[bottom], let i = frame[inner], let o = frame[outer] else { return nil }
        let width = Double(hypot(i.x - o.x, i.y - o.y))
        return width > 0 ? Double(hypot(t.x - b.x, t.y - b.y)) / width : nil
    }

    /// The rest: the median of each value.
    static func median(of all: [FaceExtras]) -> FaceExtras? {
        guard let ol = all.map(\.openLeft).median, let or = all.map(\.openRight).median,
              let lx = all.map({ Double($0.cornerLeft.x) }).median, let ly = all.map({ Double($0.cornerLeft.y) }).median,
              let rx = all.map({ Double($0.cornerRight.x) }).median, let ry = all.map({ Double($0.cornerRight.y) }).median
        else { return nil }
        return FaceExtras(openLeft: ol, openRight: or, cornerLeft: CGPoint(x: lx, y: ly), cornerRight: CGPoint(x: rx, y: ry))
    }

    /// Share of the rest opening that closed, per side (0 = as at rest, 1 = shut; never below 0).
    func closing(from rest: FaceExtras) -> (left: Double, right: Double) {
        (rest.openLeft > 0 ? max(0, 1 - openLeft / rest.openLeft) : 0,
         rest.openRight > 0 ? max(0, 1 - openRight / rest.openRight) : 0)
    }

    /// How far each mouth corner is from where it rested, in eye spans.
    func cornerShift(from rest: FaceExtras) -> (left: Double, right: Double) {
        (Double(hypot(cornerLeft.x - rest.cornerLeft.x, cornerLeft.y - rest.cornerLeft.y)),
         Double(hypot(cornerRight.x - rest.cornerRight.x, cornerRight.y - rest.cornerRight.y)))
    }
}

/// One frame of a rep, kept to read the extras near the movement's peak.
struct FaceExtraSample {
    /// The movement's own size on this frame (the larger side's change from rest).
    var activity: Double
    var closing: (left: Double, right: Double)
    var shift: (left: Double, right: Double)

    /// Frames at or above this share of the rep's peak activity are "near the peak".
    static let nearPeak = 0.7

    /// Synkinesis and eye closure of a rep from its samples.
    static func measure(_ samples: [FaceExtraSample], movement: FaceMovement,
                        weaker: BodySide?) -> (FaceSynkinesis?, FaceEyeClosure?) {
        guard let peak = samples.map(\.activity).max(), peak > 0 else { return (nil, nil) }
        let top = samples.filter { $0.activity >= nearPeak * peak }
        guard !top.isEmpty else { return (nil, nil) }
        let region = movement.watches
        let values: (left: [Double], right: [Double]) = region == .eye
            ? (top.map(\.closing.left), top.map(\.closing.right))
            : (top.map(\.shift.left), top.map(\.shift.right))
        var synkinesis: FaceSynkinesis?
        if let left = values.left.median, let right = values.right.median {
            synkinesis = FaceSynkinesis.grade(region: region, left: left, right: right, weaker: weaker)
        }
        var closure: FaceEyeClosure?
        if movement.id == FaceLibrary.eyeClosure.id,
           let left = top.map(\.closing.left).median, let right = top.map(\.closing.right).median {
            closure = FaceEyeClosure(left: min(100, 100 * left), right: min(100, 100 * right))
        }
        return (synkinesis, closure)
    }
}

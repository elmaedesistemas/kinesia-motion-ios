//
//  TestPoses.swift
//  KinesiaMotion
//
//  Created by Deivy Mejia Ruiz on 4/10/26.
//

import CoreGraphics
import Foundation
@testable import KinesiaMotion

/// Builds a right-arm pose with an exact elbow flexion.
/// `upperArm` = how far the upper arm swings away from hanging straight down.
func elbowPose(flexion: Double, upperArm: Double = 0, time: TimeInterval = 0) -> Pose {
    let r = Double.pi / 180
    let shoulder = CGPoint(x: 0, y: 0)
    let elbow = CGPoint(x: 100 * sin(upperArm * r), y: 100 * cos(upperArm * r))
    let wrist = CGPoint(
        x: elbow.x + 100 * sin((upperArm + flexion) * r),
        y: elbow.y + 100 * cos((upperArm + flexion) * r)
    )
    return Pose(points: [.rightShoulder: shoulder, .rightElbow: elbow, .rightWrist: wrist], timestamp: time)
}

/// The right shin and foot of a patient lying down, seen from the side, with nothing else in view.
/// `foot` = degrees from neutral: positive toward the shin. `roll` turns the whole image, as a tilted
/// phone does; `flipped` films from the other side.
func lyingFootPose(foot: Double, roll: Double = 0, flipped: Bool = false, time: TimeInterval = 0) -> Pose {
    let r = Double.pi / 180
    let sole = (90 + foot) * r   // from "away from the knee" (0) through the ceiling (90) to the knee
    let points: [Joint: (Double, Double)] = [
        .rightKnee: (-300, 0), .rightAnkle: (0, 0), .rightHeel: (30, 20),
        .rightToe: (30 + 150 * cos(sole), 20 - 150 * sin(sole)),
    ]
    return Pose(points: points.mapValues { x, y in
        let fx = flipped ? -x : x
        return CGPoint(x: 500 + fx * cos(roll * r) - y * sin(roll * r), y: 500 + fx * sin(roll * r) + y * cos(roll * r))
    }, timestamp: time, imageSize: CGSize(width: 1000, height: 1000))
}

func isClose(_ value: Double?, _ expected: Double) -> Bool {
    guard let value else { return false }
    return abs(value - expected) < 0.001
}


/// 0 → peak → 0 in 10° steps, at ~24 FPS. The exact peak is always included.
func oneRep(peak: Double, upperArm: Double = 0, startingAt start: TimeInterval = 0) -> [Pose] {
    var up = Array(stride(from: 0.0, to: peak, by: 10))
    up.append(peak)
    let angles = up + up.reversed().dropFirst()
    return angles.enumerated().map { index, angle in
        elbowPose(flexion: angle, upperArm: upperArm, time: start + Double(index) / 24)
    }
}

/// A person standing still with arms by their sides, as 2D pixels (y down).
/// Each side's shoulder, hip, knee and ankle are stacked vertically, so the same pose
/// works for side and front views: every measure in the library reads ~0 here.
func standingPose(time: TimeInterval = 0) -> Pose {
    var points: [Joint: CGPoint] = [.nose: CGPoint(x: 0, y: -40), .neck: CGPoint(x: 0, y: 0), .root: CGPoint(x: 0, y: 300)]
    for side in BodySide.allCases {
        let x: CGFloat = side == .left ? 60 : -60
        points[.ear(side)] = CGPoint(x: x / 3, y: -50)
        points[.shoulder(side)] = CGPoint(x: x, y: 0)
        points[.elbow(side)] = CGPoint(x: x, y: 150)
        points[.wrist(side)] = CGPoint(x: x, y: 280)
        points[.hip(side)] = CGPoint(x: x * 0.7, y: 300)
        points[.knee(side)] = CGPoint(x: x * 0.7, y: 500)
        points[.ankle(side)] = CGPoint(x: x * 0.7, y: 700)
        points[.heel(side)] = CGPoint(x: x * 0.7 - 20, y: 730)
        points[.toe(side)] = CGPoint(x: x * 0.7 + 80, y: 730)
        // The forefoot level, as the foot detector would see it.
        points[.bigToe(side)] = CGPoint(x: x * 0.7 - (x > 0 ? 15 : -15), y: 735)
        points[.smallToe(side)] = CGPoint(x: x * 0.7 + (x > 0 ? 15 : -15), y: 735)
    }
    return Pose(points: points, timestamp: time)
}

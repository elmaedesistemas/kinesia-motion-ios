//
//  RepMotion.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 19/12/26.
//
//  One repetition as body points over time, so it can be played back (for example on a 3D avatar)
//  without keeping any video. `MotionRecorder` keeps the last seconds of poses and, when a clean
//  rep ends, cuts it out; the session keeps the rep with the highest peak.
//

import CoreGraphics
import Foundation

/// One repetition, frame by frame. Encodes to compact JSON (see `encoded()`), the same on Android.
public struct RepMotion: Sendable, Equatable, Codable {
    /// Where the points come from.
    public enum Space: String, Sendable, Codable {
        /// 3D, in meters, y up, the patient's real left and right. Origin depends on the source.
        case world
        /// The camera image: x right and y up, in image heights (0...1 for a point in view), z = 0.
        case image
    }

    /// The joints a motion carries, in this order. Three numbers per joint per frame.
    public static let joints: [Joint] = [
        .nose, .leftEar, .rightEar, .neck,
        .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist,
        .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle, .leftToe, .rightToe,
    ]

    public var version = 1
    public var space: Space
    /// Peak of the rep, in the exercise's unit.
    public var peak: Double
    /// Seconds from the first frame.
    public var times: [Double]
    /// The measured value at each frame (smoothed, as on screen). nil while not measured.
    public var values: [Double?]
    /// Per frame: x, y, z for each of `joints`, nil where the joint wasn't seen.
    public var points: [[Double?]]

    enum CodingKeys: String, CodingKey {
        case version, space, peak, joints
        case times = "t"
        case values = "value"
        case points
    }

    public init(space: Space, peak: Double, times: [Double], values: [Double?], points: [[Double?]]) {
        self.space = space
        self.peak = peak
        self.times = times
        self.values = values
        self.points = points
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        space = try c.decode(Space.self, forKey: .space)
        peak = try c.decode(Double.self, forKey: .peak)
        times = try c.decode([Double].self, forKey: .times)
        values = try c.decode([Double?].self, forKey: .values)
        let names = try c.decode([String].self, forKey: .joints)
        let raw = try c.decode([[Double?]].self, forKey: .points)
        // Reorders to `joints`, so a file written with another list still reads.
        let index = names.enumerated().reduce(into: [String: Int]()) { $0[$1.element] = $1.offset }
        points = raw.map { frame in
            Self.joints.flatMap { joint -> [Double?] in
                guard let i = index[joint.rawValue], frame.count >= i * 3 + 3 else { return [nil, nil, nil] }
                return Array(frame[(i * 3)..<(i * 3 + 3)])
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(space, forKey: .space)
        try c.encode(peak, forKey: .peak)
        try c.encode(Self.joints.map(\.rawValue), forKey: .joints)
        try c.encode(times, forKey: .times)
        try c.encode(values, forKey: .values)
        try c.encode(points, forKey: .points)
    }

    /// Compact JSON for storing (about 10–40 KB for a few seconds).
    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public var duration: Double { times.last ?? 0 }

    /// Where `joint` is at frame `index`, or nil.
    public func point(_ joint: Joint, at index: Int) -> SIMD3<Double>? {
        guard let j = Self.joints.firstIndex(of: joint), points.indices.contains(index) else { return nil }
        let frame = points[index]
        guard let x = frame[j * 3], let y = frame[j * 3 + 1], let z = frame[j * 3 + 2] else { return nil }
        return SIMD3(x, y, z)
    }
}

/// Keeps the last seconds of poses and cuts out a finished rep.
struct MotionRecorder {
    /// How far back the recorder keeps poses.
    var keep: TimeInterval = 15
    /// Frames kept per second in a cut rep (fewer if the camera gave fewer).
    var fps: Double = 30
    /// Share of frames that must have 3D points for the rep to be stored in 3D.
    var worldShare = 0.8

    private var frames: [(pose: Pose, value: Double?)] = []

    mutating func add(_ pose: Pose, value: Double?) {
        frames.append((pose, value))
        let oldest = pose.timestamp - keep
        if let first = frames.firstIndex(where: { $0.pose.timestamp >= oldest }), first > 0 {
            frames.removeFirst(first)
        }
    }

    mutating func clear() { frames.removeAll() }

    /// The rep that just ended on the last frame, from rest to rest, with a little margin.
    func cut(_ rep: Rep, margin: TimeInterval = 0.25) -> RepMotion? {
        guard let end = frames.last?.pose.timestamp else { return nil }
        let start = end - rep.duration - margin
        var slice = frames.filter { $0.pose.timestamp >= start }
        guard slice.count >= 2 else { return nil }

        // No more than `fps` frames per second.
        var thinned: [(pose: Pose, value: Double?)] = []
        for frame in slice where thinned.last.map({ frame.pose.timestamp - $0.pose.timestamp >= 1 / fps - 1e-6 }) ?? true {
            thinned.append(frame)
        }
        slice = thinned

        let withWorld = slice.filter { frame in RepMotion.joints.contains { frame.pose.world[$0] != nil } }.count
        let space: RepMotion.Space = Double(withWorld) >= Double(slice.count) * worldShare ? .world : .image
        let t0 = slice[0].pose.timestamp
        let round = { (value: Double, places: Double) in (value * places).rounded() / places }

        let points = slice.map { frame -> [Double?] in
            RepMotion.joints.flatMap { joint -> [Double?] in
                let p: SIMD3<Double>?
                switch space {
                case .world:
                    p = frame.pose.world[joint]
                case .image:
                    let height = Double(frame.pose.imageSize?.height ?? 1)
                    p = frame.pose[joint].map { SIMD3(Double($0.x) / height, -Double($0.y) / height, 0) }
                }
                guard let p else { return [nil, nil, nil] }
                return [round(p.x, 1000), round(p.y, 1000), round(p.z, 1000)]
            }
        }
        return RepMotion(
            space: space,
            peak: round(rep.peak, 10),
            times: slice.map { round($0.pose.timestamp - t0, 1000) },
            values: slice.map { $0.value.map { round($0, 10) } },
            points: points
        )
    }
}

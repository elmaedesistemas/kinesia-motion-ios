//
//  ExerciseLibrary.swift
//  KinesiaMotion
//
//  Created by Deivy Mejia Ruiz on 4/10/26.
//

import Foundation

/// The built-in catalog. Each exercise is data, not code: adding one never touches the engine.
public enum ExerciseLibrary {
    /// Elbow bend (degrees) the shoulder exercises still take as a straight arm. The camera reads an
    /// arm moving fast with ~10° of noise at the elbow, so 25° flagged straight arms as bent.
    private static let elbowStraightTolerance = 35.0

    /// Elbow flexion, standing, seen from the side.
    /// Form: the upper arm stays by the body, so the shoulder can't do the work.
    public static let elbowFlexion = ExerciseDefinition(
        id: "elbow.flexion",
        region: .elbow,
        view: .side,
        kind: .reps(low: 30, high: 90),
        primary: .flexion(a: "shoulder", vertex: "elbow", b: "wrist"),
        rules: [
            FormRule(
                feedback: .keepUpperArmStill,
                measure: .fromVertical(from: "shoulder", to: "elbow"),
                allowed: 0...30
            )
        ],
        defaultTarget: 120
    )

    /// Standing knee flexion (heel to glute), seen from the side.
    /// Form: the thigh stays vertical and the trunk upright, so it isn't a squat or a lean.
    public static let kneeFlexionStanding = ExerciseDefinition(
        id: "knee.flexion.standing",
        region: .knee,
        view: .side,
        kind: .reps(low: 20, high: 60),
        primary: .flexion(a: "hip", vertex: "knee", b: "ankle"),
        rules: [
            FormRule(
                feedback: .keepThighStill,
                measure: .fromVertical(from: "hip", to: "knee"),
                allowed: 0...25
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...20
            )
        ],
        defaultTarget: 110
    )

    // MARK: - Shoulder

    /// Shoulder flexion (arm forward and up), standing, seen from the side.
    /// Form: the elbow stays straight and the trunk doesn't lean back to fake height.
    public static let shoulderFlexion = ExerciseDefinition(
        id: "shoulder.flexion",
        region: .shoulder,
        view: .side,
        kind: .reps(low: 30, high: 90),
        primary: .fromVertical(from: "shoulder", to: "elbow"),
        rules: [
            FormRule(
                feedback: .keepElbowStraight,
                measure: .flexion(a: "shoulder", vertex: "elbow", b: "wrist"),
                allowed: 0...elbowStraightTolerance
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 160
    )

    /// Shoulder abduction (arm out to the side and up), standing, seen from the front.
    /// Form: elbow straight, no shrugging and no leaning to the other side.
    public static let shoulderAbduction = ExerciseDefinition(
        id: "shoulder.abduction",
        region: .shoulder,
        view: .front,
        kind: .reps(low: 30, high: 90),
        primary: .fromVertical(from: "shoulder", to: "elbow"),
        rules: [
            FormRule(
                feedback: .keepElbowStraight,
                measure: .flexion(a: "shoulder", vertex: "elbow", b: "wrist"),
                allowed: 0...elbowStraightTolerance
            ),
            FormRule(
                feedback: .keepShouldersLevel,
                measure: .tilt(a: "shoulder", b: "opposite.shoulder"),
                allowed: 0...15
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 160
    )

    /// Shoulder extension (straight arm back behind the body), standing, seen from the side.
    /// The angle has no direction, so the arm must go back, as the app asks.
    /// Form: elbow straight and the trunk doesn't lean forward to add degrees.
    public static let shoulderExtension = ExerciseDefinition(
        id: "shoulder.extension",
        region: .shoulder,
        view: .side,
        kind: .reps(low: 15, high: 30),
        primary: .fromVertical(from: "shoulder", to: "elbow"),
        rules: [
            FormRule(
                feedback: .keepElbowStraight,
                measure: .flexion(a: "shoulder", vertex: "elbow", b: "wrist"),
                allowed: 0...elbowStraightTolerance
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 50
    )

    // MARK: - Hip

    /// Standing hip flexion with the knee bent (marching), seen from the side.
    /// Form: the trunk stays upright, so leaning back doesn't add degrees.
    public static let hipFlexionStanding = ExerciseDefinition(
        id: "hip.flexion.standing",
        region: .hip,
        view: .side,
        kind: .reps(low: 20, high: 50),
        primary: .fromVertical(from: "hip", to: "knee"),
        rules: [
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 90
    )

    /// Standing hip abduction (leg out to the side), seen from the front.
    /// Form: knee straight, hips level (no hiking the pelvis) and trunk upright.
    public static let hipAbductionStanding = ExerciseDefinition(
        id: "hip.abduction.standing",
        region: .hip,
        view: .front,
        kind: .reps(low: 10, high: 20),
        primary: .fromVertical(from: "hip", to: "ankle"),
        rules: [
            FormRule(
                feedback: .keepKneeStraight,
                measure: .flexion(a: "hip", vertex: "knee", b: "ankle"),
                allowed: 0...20
            ),
            FormRule(
                feedback: .keepHipsLevel,
                measure: .tilt(a: "hip", b: "opposite.hip"),
                allowed: 0...10
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 40
    )

    /// Standing hip extension (straight leg back), seen from the side, holding a chair.
    /// The angle has no direction, so the leg must go back, as the app asks.
    /// Form: knee straight and trunk upright: leaning forward is how the back fakes hip extension.
    public static let hipExtensionStanding = ExerciseDefinition(
        id: "hip.extension.standing",
        region: .hip,
        view: .side,
        kind: .reps(low: 8, high: 15),
        primary: .fromVertical(from: "hip", to: "ankle"),
        rules: [
            FormRule(
                feedback: .keepKneeStraight,
                measure: .flexion(a: "hip", vertex: "knee", b: "ankle"),
                allowed: 0...20
            ),
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...15
            )
        ],
        defaultTarget: 20
    )

    // MARK: - Ankle

    /// Ankle dorsiflexion as a weight-bearing lunge, seen from the side, held at the end.
    /// 2D pose has no toe landmark, so we read the shin's forward lean (tibial inclination),
    /// which tracks dorsiflexion while the heel stays on the floor. The app must ask for that.
    public static let ankleDorsiflexionLunge = ExerciseDefinition(
        id: "ankle.dorsiflexion.lunge",
        region: .ankle,
        view: .side,
        kind: .hold(threshold: 15, seconds: 3),
        primary: .fromVertical(from: "knee", to: "ankle"),
        rules: [
            FormRule(
                feedback: .keepTrunkUpright,
                measure: .fromVertical(from: "shoulder", to: "hip"),
                allowed: 0...30
            )
        ],
        defaultTarget: 35
    )

    /// Ankle dorsiflexion lying down, without weight, seen from the side: the way it's taken with a
    /// goniometer. 0° is the foot square to the shin; toes toward the shin is positive.
    /// Reads the sole (heel to toe) against the shin, so only the shin and foot have to be in view
    /// and the phone's tilt doesn't matter. Between reps the foot goes back to neutral.
    public static let ankleDorsiflexionLying = ExerciseDefinition(
        id: "ankle.dorsiflexion.lying",
        region: .ankle,
        view: .side,
        kind: .reps(low: 2, high: 6),
        primary: .closing(from: "ankle", to: "knee", otherFrom: "heel", otherTo: "toe"),
        defaultTarget: 20
    )

    /// Ankle plantarflexion lying down (toes away from the shin), seen from the side.
    /// The same lines and neutral as `ankleDorsiflexionLying`, the other way.
    public static let anklePlantarflexionLying = ExerciseDefinition(
        id: "ankle.plantarflexion.lying",
        region: .ankle,
        view: .side,
        kind: .reps(low: 10, high: 20),
        primary: .opening(from: "ankle", to: "knee", otherFrom: "heel", otherTo: "toe"),
        defaultTarget: 45
    )

    /// Ankle inversion lying face up, knee straight, the phone at the feet looking at the soles.
    /// Reads the forefoot (small toe to big toe) against the line of the knees: 0° is the forefoot
    /// level with the knees, positive is the big toe rising (the sole turning in).
    /// Needs the big and small toe, which only a foot detector gives (see `RTMPoseFoot`).
    /// Targets are provisional until a physio compares them with a goniometer.
    public static let ankleInversionLying = ExerciseDefinition(
        id: "ankle.inversion.lying",
        region: .ankle,
        view: .front,
        kind: .reps(low: 5, high: 12),
        primary: .lift(from: "smallToe", to: "bigToe", level: "knee", levelTo: "opposite.knee"),
        defaultTarget: 35
    )

    /// Ankle eversion lying face up (the sole turning out): the same lines as
    /// `ankleInversionLying`, the other way, so positive is the small toe rising.
    public static let ankleEversionLying = ExerciseDefinition(
        id: "ankle.eversion.lying",
        region: .ankle,
        view: .front,
        kind: .reps(low: 3, high: 8),
        primary: .lift(from: "bigToe", to: "smallToe", level: "knee", levelTo: "opposite.knee"),
        defaultTarget: 15
    )

    // MARK: - Neck

    /// Neck side bend (ear toward shoulder), seated or standing, seen from the front.
    /// Form: shoulders stay level, so the ear comes down instead of the shoulder going up.
    /// The tilt has no direction: run it once per side.
    public static let neckLateralFlexion = ExerciseDefinition(
        id: "neck.lateralFlexion",
        region: .neck,
        view: .front,
        kind: .reps(low: 10, high: 20),
        primary: .tilt(a: "ear", b: "opposite.ear"),
        rules: [
            FormRule(
                feedback: .keepShouldersLevel,
                measure: .tilt(a: "shoulder", b: "opposite.shoulder"),
                allowed: 0...10
            )
        ],
        defaultTarget: 40
    )

    // MARK: - Trunk

    /// Trunk forward bend (reach toward the floor), standing, seen from the side.
    /// 2D pose has no spine points, so we read the trunk's lean from vertical (shoulder over hip):
    /// it adds lumbar and hip flexion, like the inclinometer at the shoulders.
    /// Form: knees straight, so bending them doesn't buy depth.
    public static let trunkFlexion = ExerciseDefinition(
        id: "trunk.flexion",
        region: .back,
        view: .side,
        kind: .reps(low: 20, high: 45),
        primary: .fromVertical(from: "shoulder", to: "hip"),
        rules: [
            FormRule(
                feedback: .keepKneeStraight,
                measure: .flexion(a: "hip", vertex: "knee", b: "ankle"),
                allowed: 0...20
            )
        ],
        defaultTarget: 70
    )

    /// Trunk side bend (hand slides down the thigh), standing, seen from the front.
    /// Reads the midline (between the shoulders to between the hips) against vertical.
    /// The angle has no direction: run it once per side.
    /// Form: hips level, so the pelvis doesn't shift to fake the bend.
    public static let trunkLateralFlexion = ExerciseDefinition(
        id: "trunk.lateralFlexion",
        region: .back,
        view: .front,
        kind: .reps(low: 10, high: 20),
        primary: .fromVertical(from: "neck", to: "root"),
        rules: [
            FormRule(
                feedback: .keepHipsLevel,
                measure: .tilt(a: "hip", b: "opposite.hip"),
                allowed: 0...10
            )
        ],
        defaultTarget: 30
    )

    public static let all: [ExerciseDefinition] = [
        elbowFlexion,
        kneeFlexionStanding,
        shoulderFlexion,
        shoulderAbduction,
        hipFlexionStanding,
        hipAbductionStanding,
        ankleDorsiflexionLunge,
        neckLateralFlexion,
        shoulderExtension,
        hipExtensionStanding,
        trunkFlexion,
        trunkLateralFlexion,
        ankleDorsiflexionLying,
        anklePlantarflexionLying,
        ankleInversionLying,
        ankleEversionLying
    ]

    public static func definition(id: String) -> ExerciseDefinition? {
        all.first { $0.id == id }
    }

    public static func definitions(for region: BodyRegion) -> [ExerciseDefinition] {
        all.filter { $0.region == region }
    }

    // MARK: - JSON

    /// Reads exercises from JSON: a file bundled with the app today, a download tomorrow.
    public static func decode(from data: Data) throws -> [ExerciseDefinition] {
        try JSONDecoder().decode([ExerciseDefinition].self, from: data)
    }

    public static func encode(_ definitions: [ExerciseDefinition]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(definitions)
    }
}

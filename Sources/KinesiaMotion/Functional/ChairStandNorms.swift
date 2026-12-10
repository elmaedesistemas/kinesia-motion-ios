//
//  ChairStandNorms.swift
//  KinesiaMotion
//
//  Created by Deiby Mejia Ruiz on 9/12/26.
//
//  Reference scores for the 30-second chair stand test, from CDC STEADI ("Assessment: 30-Second
//  Chair Stand", based on Rikli & Jones). Only ages 60–94 have references.
//

/// Sex as the references use it. The test asks; "prefer not to say" means no reference.
public enum ReferenceSex: String, Sendable, Codable, CaseIterable {
    case female, male
}

public enum ChairStandNorms {
    /// The score below which a result is "below average" for the age and sex (CDC STEADI).
    /// nil outside 60–94: there's no published reference there.
    public static func belowAverageCutoff(age: Int, sex: ReferenceSex) -> Int? {
        let row: (female: Int, male: Int)? = switch age {
        case 60...64: (12, 14)
        case 65...69: (11, 12)
        case 70...74: (10, 12)
        case 75...79: (10, 11)
        case 80...84: (9, 10)
        case 85...89: (8, 8)
        case 90...94: (4, 7)
        default: nil
        }
        guard let row else { return nil }
        return sex == .female ? row.female : row.male
    }

    /// Whether `stands` is below the reference. nil when there's no reference for the age.
    public static func isBelowAverage(stands: Int, age: Int, sex: ReferenceSex) -> Bool? {
        belowAverageCutoff(age: age, sex: sex).map { stands < $0 }
    }
}

//
//  main.swift
//  KinesiaMotion
//
//  Created by Deivy Mejia Ruiz on 24/10/26.
//
//  Compares Kinesia's angles with a goniometer.
//
//      swift run kinesia-validate path/to/mediciones.csv [--detector mediapipe|vision]
//
//  Videos are looked up next to the CSV.
//  - mediapipe (default): the apps' detector. Reads the landmarks that
//    Validation/mediapipe/extract_poses.py saved next to each video, measures in 2D and keeps the
//    peak after the app's smoothing, as a session would save it. Writes resultados.csv.
//  - vision: Apple Vision on this Mac, in 2D and 3D, with the median of the 5 highest frames.
//    Writes resultados-vision.csv and resultados-vision-3d.csv.
//

import Foundation
import KinesiaMotion
import KinesiaMotionVision
import KinesiaValidation

enum Detector: String {
    case mediapipe, vision
}

var arguments = Array(CommandLine.arguments.dropFirst())
var detector = Detector.mediapipe
if let flag = arguments.firstIndex(of: "--detector") {
    guard flag + 1 < arguments.count, let chosen = Detector(rawValue: arguments[flag + 1]) else {
        print("--detector: usa mediapipe o vision")
        exit(1)
    }
    detector = chosen
    arguments.removeSubrange(flag...flag + 1)
}

guard let csvPath = arguments.first else {
    print("""
    Uso: swift run kinesia-validate mediciones.csv [--detector mediapipe|vision]

    El CSV lleva una línea por medición:
        video,ejercicio,lado,goniometro,espejo
        codo-01.mov,codo,derecho,132,no

    Ejercicios: \(["codo", "rodilla", "hombro-flexion", "hombro-abduccion", "cadera-flexion", "cadera-abduccion", "tobillo", "cuello"].joined(separator: ", "))

    --detector mediapipe (por defecto): el mismo detector y modelo que las apps. Antes, extrae los puntos:
        python3 Validation/mediapipe/extract_poses.py mediciones.csv --model pose_landmarker_full.task
    --detector vision: Apple Vision en esta Mac, en 2D y 3D (no es lo que usan las apps).
    """)
    exit(1)
}

let csvURL = URL(fileURLWithPath: csvPath)
let folder = csvURL.deletingLastPathComponent()

let trials: [ValidationTrial]
do {
    trials = try Validation.parseTrials(csv: String(contentsOf: csvURL, encoding: .utf8))
} catch {
    print("No pude leer \(csvURL.lastPathComponent): \(error)")
    exit(1)
}
guard !trials.isEmpty else {
    print("El CSV no tiene mediciones.")
    exit(1)
}

typealias Peak = (angle: Double, frames: Int)

/// One column of results: what is measured and where it is written.
struct Output {
    let title: String
    let file: String
    var results: [ValidationResult] = []
}

func describe(_ peak: Peak?, _ goniometer: Double) -> String {
    guard let peak else { return "–" }
    return "\(String(format: "%.1f", peak.angle))° (\(String(format: "%+.1f", peak.angle - goniometer))°)"
}

var outputs: [Output]
switch detector {
case .mediapipe:
    outputs = [Output(title: "MediaPipe · 2D, como las apps", file: "resultados.csv")]
case .vision:
    outputs = [Output(title: "Vision · 2D, sobre la imagen", file: "resultados-vision.csv"),
               Output(title: "Vision · 3D, con profundidad", file: "resultados-vision-3d.csv")]
}

/// The peaks of one video, in the order of `outputs`; nil where nothing was measured.
func measure(_ trial: ValidationTrial, video: URL, label: String, with detector: Detector) async -> [Peak?]? {
    switch detector {
    case .mediapipe:
        let landmarks = MediaPipeRecording.url(forVideo: video)
        guard FileManager.default.fileExists(atPath: landmarks.path) else {
            print("\(label): faltan los puntos de MediaPipe (\(landmarks.lastPathComponent)). Corre extract_poses.py primero.")
            return nil
        }
        do {
            let poses = try MediaPipeRecording.load(landmarks).poses(mirrored: trial.mirrored)
            let peak = Validation.smoothedPeak(in: poses, exercise: trial.exercise, side: trial.side, space: .image)
            if peak == nil {
                print("\(label): no se vieron las articulaciones en \(poses.count) cuadros. ¿Cuerpo completo y de perfil?")
            } else {
                print("\(label): goniómetro \(Int(trial.goniometer))° · Kinesia \(describe(peak, trial.goniometer))")
            }
            return [peak]
        } catch {
            print("\(label): no pude leer \(landmarks.lastPathComponent) (\(error))")
            return nil
        }

    case .vision:
        do {
            // One pass gives both: the 2D points and the 3D ones.
            let poses = try await VideoPoseProvider(url: video, mirrored: trial.mirrored, world: true).readAll()
            let flat = Validation.peakAngle(in: poses, exercise: trial.exercise, side: trial.side, space: .image)
            let deep = Validation.peakAngle(in: poses, exercise: trial.exercise, side: trial.side, space: .world)
            if flat == nil, deep == nil {
                print("\(label): no se vieron las articulaciones en \(poses.count) cuadros. ¿Cuerpo completo y de perfil?")
            } else {
                print("\(label): goniómetro \(Int(trial.goniometer))° · 2D \(describe(flat, trial.goniometer)) · 3D \(describe(deep, trial.goniometer))")
            }
            return [flat, deep]
        } catch {
            print("\(label): no pude leer el video (\(error))")
            return nil
        }
    }
}

print("Analizando \(trials.count) video(s) con \(detector == .mediapipe ? "MediaPipe (como las apps)" : "Apple Vision")…\n")

for (index, trial) in trials.enumerated() {
    let videoURL = folder.appendingPathComponent(trial.video)
    let label = "[\(index + 1)/\(trials.count)] \(trial.video)"
    var peaks: [Peak?]?

    if detector == .vision, !FileManager.default.fileExists(atPath: videoURL.path) {
        print("\(label): no encontré el archivo")
    } else {
        peaks = await measure(trial, video: videoURL, label: label, with: detector)
    }
    for column in outputs.indices {
        let peak = peaks.flatMap { column < $0.count ? $0[column] : nil }
        outputs[column].results.append(ValidationResult(trial: trial, kinesia: peak?.angle, measuredFrames: peak?.frames ?? 0))
    }
}

for output in outputs {
    print("\n\(output.title)\n")
    print(Validation.report(Validation.summarize(output.results)))

    let file = folder.appendingPathComponent(output.file)
    do {
        try Validation.resultsCSV(output.results).write(to: file, atomically: true, encoding: .utf8)
        print("\nDetalle por medición: \(file.path)")
    } catch {
        print("\nNo pude escribir \(file.path): \(error)")
    }
}

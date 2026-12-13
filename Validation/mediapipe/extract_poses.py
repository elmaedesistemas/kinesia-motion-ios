#
#  extract_poses.py
#  KinesiaMotion
#
#  Created by Deiby Mejia Ruiz on 13/12/26.
#
#  Runs MediaPipe's Pose Landmarker (the detector of the Kinesia apps) on every video of a
#  goniometer validation CSV and saves its landmarks next to each video, as
#  <video>.mediapipe.json, for `swift run kinesia-validate`. MediaPipe's iOS framework doesn't
#  run on macOS, so this step runs in Python with the same model file and the same options as the
#  app's MediaPipePoseProvider: video mode, one pose, frames upright, at most 30 per second.
#
#  Usage:
#      python3 extract_poses.py mediciones.csv --model pose_landmarker_full.task [--force]
#
#  Needs: pip install mediapipe opencv-python-headless (see INSTRUCCIONES.md).
#

import argparse
import csv
import json
import sys
from pathlib import Path

# Same cap as VideoPoseProvider and the live camera: extra frames add time, not information.
MAX_FPS = 30


def video_column(header):
    names = [name.strip().lower() for name in header]
    for name in ("video", "archivo", "file"):
        if name in names:
            return names.index(name)
    return 0


def read_videos(csv_path):
    with open(csv_path, newline="", encoding="utf-8-sig") as handle:
        rows = [row for row in csv.reader(handle) if row and not row[0].strip().startswith("#")]
    if not rows:
        return []
    column = video_column(rows[0])
    return [row[column].strip() for row in rows[1:] if column < len(row) and row[column].strip()]


def landmarker_for(model):
    from mediapipe.tasks.python import BaseOptions, vision

    options = vision.PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(model)),
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1,
    )
    return vision.PoseLandmarker.create_from_options(options)


def extract(video, model):
    import cv2
    import mediapipe as mp

    capture = cv2.VideoCapture(str(video))
    # iPhone videos are stored sideways with a rotation tag: read them upright, as the app sees them.
    if hasattr(cv2, "CAP_PROP_ORIENTATION_AUTO"):
        capture.set(cv2.CAP_PROP_ORIENTATION_AUTO, 1)
    if not capture.isOpened():
        raise RuntimeError("no se pudo abrir el video")

    fps = capture.get(cv2.CAP_PROP_FPS) or 30
    step = max(1, round(fps / MAX_FPS))
    frames, width, height = [], 0, 0
    last_ms = -1
    # A fresh landmarker per video: video mode tracks between frames and needs rising timestamps.
    with landmarker_for(model) as landmarker:
        index = 0
        while True:
            ok, frame = capture.read()
            if not ok:
                break
            if index % step:
                index += 1
                continue
            height, width = frame.shape[:2]
            ms = int(index * 1000 / fps)
            index += 1
            if ms <= last_ms:
                continue
            last_ms = ms
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            result = landmarker.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), ms)
            points = result.pose_landmarks[0] if result.pose_landmarks else []
            frames.append({
                "t": round(ms / 1000, 4),
                "landmarks": [[round(p.x, 6), round(p.y, 6), round(p.visibility or 0, 4)] for p in points],
            })
    capture.release()
    return {
        "detector": "mediapipe-pose-landmarker",
        "mediapipe": mp.__version__,
        "model": Path(model).name,
        "width": width,
        "height": height,
        "frames": frames,
    }


def main():
    parser = argparse.ArgumentParser(description="Extrae los puntos de MediaPipe de cada video del CSV.")
    parser.add_argument("csv", type=Path, help="el CSV de mediciones; los videos van en la misma carpeta")
    parser.add_argument("--model", type=Path, required=True,
                        help="pose_landmarker_full.task, el mismo archivo que lleva la app")
    parser.add_argument("--force", action="store_true", help="vuelve a extraer aunque ya exista el .json")
    args = parser.parse_args()

    try:
        import cv2  # noqa: F401
        import mediapipe  # noqa: F401
    except ImportError:
        sys.exit("Falta instalar: pip install mediapipe opencv-python-headless (ver INSTRUCCIONES.md)")
    if not args.model.exists():
        sys.exit(f"No encontré el modelo {args.model}")

    videos = read_videos(args.csv)
    if not videos:
        sys.exit("El CSV no tiene mediciones.")

    folder = args.csv.resolve().parent
    failed = 0
    for number, name in enumerate(videos, start=1):
        video = folder / name
        output = folder / f"{name}.mediapipe.json"
        label = f"[{number}/{len(videos)}] {name}"
        if output.exists() and not args.force:
            print(f"{label}: ya estaba, lo salto (--force para repetirlo)")
            continue
        if not video.exists():
            print(f"{label}: no encontré el archivo")
            failed += 1
            continue
        try:
            data = extract(video, args.model)
        except Exception as error:  # report and keep going with the other videos
            print(f"{label}: no pude leerlo ({error})")
            failed += 1
            continue
        output.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
        seen = sum(1 for frame in data["frames"] if frame["landmarks"])
        print(f"{label}: {seen} de {len(data['frames'])} cuadros con persona · {data['width']}×{data['height']}")

    print("\nListo. Ahora: swift run kinesia-validate", args.csv)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

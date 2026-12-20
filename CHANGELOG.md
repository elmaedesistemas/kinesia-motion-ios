# Changelog

## 0.19.0 · 2026-12-20

Synkinesis and eye closure in the face module, from the points the face detector already gives.

- `FaceRep.synkinesis` (`FaceSynkinesis`): while a movement is near its peak, how much the part of the face
  it shouldn't move did, per side: the eye closing during the nose and mouth movements, the mouth corner
  moving during the brow and eye movements (`FaceMovement.watches`, `FaceRegion`). Graded 0–3 (none, mild,
  moderate, severe) like the Sunnybrook synkinesis score, only on the side that didn't move more in the
  movement itself, so a healthy eye narrowing with its own strong smile isn't counted. Blinks are left out.
- `FaceRep.eyeClosure` (`FaceEyeClosure`), eye closure only: how far each eye closed (0–100% of its rest
  opening) and `incomplete`, the eye that closed 15 points less than the other.
- `FaceSynkinesis.summary(of:)` and `FaceEyeClosure.summary(of:)`: one value per movement (medians, assisted
  reps left out).
- Cutoffs are provisional, not yet checked with a physio. Both are nil when the frames lack the eye lids.

## 0.18.0 · 2026-12-20

The Timed Up and Go test (CDC STEADI), seen from the side like the chair stand test.

- `TimedUpAndGoTest`: once the patient sits still it is ready; `start` on "go" starts the clock; the test
  finishes by itself when the patient sits down again after being up at least 2 s (out of view in between
  is fine), or after 120 s. `stop` ends it by hand. Events: ready, stood up (seconds after "go"), finished.
- `TimedUpAndGoResult`: total seconds, time to stand, time to sit at the end, whether it was stopped by hand
  or hit the limit, and the share of frames with the leg in view. `atFallRisk` = 12 s or more
  (`TimedUpAndGoNorms`).
- `WalkingAid` (none, cane, walker), noted with each result.
- The chair stand test and the TUG share how they read the thigh; the chair stand test behaves the same.

## 0.17.0 · 2026-12-19

The best repetition as body points, to play it back on a 3D avatar.

- `RepMotion`: one repetition frame by frame: 18 joints (`RepMotion.joints`) with x, y, z, the time
  and the measured value of each frame. `.world` keeps the 3D points (meters, y up); `.image`, when the
  phone gave no 3D for most frames, keeps the image points in image heights with y up. `encoded()`
  writes compact JSON (about 10–40 KB) that the Android SDK reads and writes the same way.
- `MotionSession.bestMotion`: the clean rep with the highest peak, cut from rest to rest from the
  last 15 seconds of poses, at up to 30 frames per second. `recordsMotion = false` keeps nothing.
  `reset()` and `configure` clear it.
- No video and no face points are kept.

## 0.16.0 · 2026-12-17

Ankle inversion and eversion, lying down, read from the feet with RTMPose.

- `Joint` gains `leftBigToe`, `rightBigToe`, `leftSmallToe` and `rightSmallToe`; `LandmarkRef` gains
  `"bigToe"` and `"smallToe"`. Neither MediaPipe nor Apple Vision gives them: they come from RTMPose-s
  (MMPose, Halpe's 26 points). A `switch` over every `Joint` needs the new cases.
- `RTMPoseFoot`: the crop of the legs (`legBox`, `Crop`, MMPose's 1.25 padding at 192 × 256), the
  decoding of its SimCC output and `adding(_:seenIn:to:mirrored:)`, which puts the toes into a pose.
  It doesn't run the model: the app runs it (Core ML on iOS) on the crop and hands the output back.
- `Measure.lift`: the signed angle of a segment against a reference line, positive when its end
  rises in the image. Stays the same when the phone is rolled.
- `ExerciseLibrary.ankleInversionLying` and `ankleEversionLying`: the forefoot (small toe → big toe)
  against the line of the knees, with the phone at the feet. 0° = forefoot level with the knees.
  Targets (35° and 15°) are provisional. `ExerciseDefinition.needsFootDetector` says which exercises need RTMPose.
- Not validated against a goniometer yet.

## 0.15.0 · 2026-12-16

Ankle lying down: dorsiflexion and plantarflexion the way they're taken with a goniometer.

- `Joint` gains `leftHeel`, `rightHeel`, `leftToe` and `rightToe`; `LandmarkRef` gains `"heel"` and
  `"toe"`. MediaPipe gives them; Apple Vision doesn't. A `switch` over every `Joint` needs the new cases.
- `Measure.closing` and `Measure.opening`: how far two segments are from a right angle, each way.
- `ExerciseLibrary.ankleDorsiflexionLying` and `anklePlantarflexionLying`: the sole against the
  shin, 0° = foot square to the shin. Only the shin and foot have to be in view.
- Not validated against a goniometer yet.

`kinesia-validate` measures with the apps' detector. It used Apple Vision while the iOS and Android
apps measure with MediaPipe Pose Landmarker, so a goniometer study validated a different detector.

- `Validation/mediapipe/extract_poses.py` runs MediaPipe's Pose Landmarker in Python (its iOS
  framework doesn't run on macOS) with the app's model file and options, and saves each video's
  landmarks as `<video>.mediapipe.json`.
- `MediaPipeRecording` turns them into poses exactly as the app's `MediaPipePoseProvider` does:
  minimum confidence 0.3, sides swapped on a mirrored video, neck and root as midpoints, 2D only.
- `Validation.smoothedPeak`: the angle the app would save, the highest value after `RepEngine`'s
  smoothing (0.5).
- MediaPipe is the default. `--detector vision` keeps the Apple Vision comparison (2D and 3D) and
  now writes `resultados-vision.csv` and `resultados-vision-3d.csv`.

## 0.14.0 · 2026-12-11

Scored movement tests (movement screen): squat, single-leg squat and lunge, scored 0–100.

- `MovementTest(kind:side:)`: learns the standing posture, counts `targetReps` reps (5 by default)
  and keeps each rep's worst moment: depth, knee toward the midline (frontal plane projection
  angle), pelvic drop and trunk lean. The squats are seen from the front; the lunge from the side.
- `MovementScoring`: each part scores 100 at its "full" mark and 0 at its "zero" mark, linear
  between; the total weighs depth 30%, alignment 30%, pelvis 20% and trunk 20% (re-weighted over
  the parts the view can see). `overall` averages the tests (each single-leg test as the mean of
  both legs) and `sideGap` gives the points between legs.
- The marks are provisional until validated with a physio.
- Same as KinesiaMotion for Android 0.14.0.

## 0.13.0 · 2026-12-11

Side to train in the facial rehab exercises. Reps counted by the side that moved more, so the
healthy side moving alone counted a rep for a patient training the weak one.

- `FaceEngine.countedSide` (`BodySide?`): with thresholds, a rep starts, ends and counts by that
  side's movement. `nil` (the default) counts by either side, as before.
- Symmetry and `weaker` are still worked out from both sides.
- Guided attempts (`guide`) ignore it: the symmetry test measures both sides.
- Same as KinesiaMotion for Android 0.13.0.

## 0.12.0 · 2026-12-11

Guided attempts for the facial symmetry test. Counting by thresholds dropped the very movements a
test is for: a weak side that barely moves, or not at all, never "counted".

- `FaceEngine.guide` (`FaceGuide`, move 4 s, relax 3 s by default): attempts follow the clock
  instead of `movement.low` / `movement.high`. `.attemptStarted` says when to move; each attempt
  ends with `.repCompleted` and keeps each side's largest change from rest, 0 and below included.
- `FaceRep.isStill`: neither side passed `movement.low`. No symmetry to tell (0, no weaker side),
  left out of `averageSymmetry`. A weak side that stays still while the other moves is 0%.
- An attempt with fewer than `minimumFrames` frames facing the camera is done again.
- Without a guide nothing changes: exercises still count by thresholds.
- Same as KinesiaMotion for Android 0.12.0.

## 0.11.0 · 2026-12-11

Fixes from a test on a phone (9/12/26), where reps were wrongly rejected or counted:

- Form rules skip frames where the detector isn't sure of the rule's joints (below
  `RepEngine.clearConfidence`). A fast arm blurs the wrist, and a wrist guessed in the wrong place
  read as a bent elbow, so shoulder flexion with a straight arm never counted.
- Shoulder flexion, abduction and extension take up to 35° of elbow bend as a straight arm
  (was 25°).
- `Rep.viewIssue`: a rep done standing the wrong way for most of it (`.turnSideways` in a
  side-view exercise, `.faceCamera` in a front-view one) is rejected, since the angle can't be read
  like that. Waving the hand at the camera while facing it counted elbow flexion reps.
  `RepEngine.viewIssue` is what the patient is doing now (`MotionSession` sets it from its
  setup check); `RepEngine.wrongViewTolerance` (0.5) is the share of a rep allowed that way.
- `SetupCheck` judges distance and edges (`.moveCloser`, `.stepBack`) on the measured limb only,
  not on a form rule's joints: hips at the bottom edge asked to "step back" with the arm in view.
- Same as KinesiaMotion for Android 0.11.0.

## 0.10.0 · 2026-12-09

The 30-second chair stand test (CDC STEADI), so the apps can run it with the camera:

- `ChairStandTest`: counts full stands from a chair in 30 s, side view. Reads the thigh from
  vertical (seated ≥ 60°, standing ≤ 25°) and the knee (≤ 30° flexion to call it standing), so a
  half stand doesn't count. Ready once the patient sits still for 0.5 s; `start(at:)` after the
  app's countdown; finishes by itself or with `stop(at:)`. More than halfway up when time runs out
  counts (CDC rule). Picks the leg the detector sees better each frame.
- `ChairStandResult`: stands, when each one happened, whether the last was a half stand, duration
  and the share of frames where the leg was seen.
- `ChairStandNorms` and `ReferenceSex`: CDC "below average" cutoffs by age (60–94) and sex.
- Same thresholds and rules as KinesiaMotion for Android 0.10.0.

## 0.9.0 · 2026-12-06

The rest of a Bell's palsy home exercise sheet (physio's sheet, 5/12/26), so the app can run it whole:

- New movements, read from MediaPipe's per-side expression coefficients: `browDown` (frown),
  `upperLipRaise`, `closedSmile` (smile with the lips closed), `lowerLipDown` (show the lower teeth),
  `pout` (mouth corners down) and `lipPress`.
- Thresholds are provisional: set above the resting noise of a patient video (99th percentile
  0.02–0.08 for these coefficients), not yet checked against a healthy face doing each one.
- `FaceLibrary.all` now lists the 11 movements in session order, top of the face to the bottom.
- Not added, because the face model can't measure them: flaring the nostrils (below the point noise),
  blowing (`cheekPuff` stays at 0) and tensing the neck (no neck points).

## 0.8.0 · 2026-12-06

Fixes from a recording of a patient with a left Bell's palsy doing the five movements (5/12/26). Same API and thresholds as KinesiaMotion for Android 0.6.0.

- `lipPucker` now reads each mouth corner's distance to the face's midline (new signal
  `towardMidline`), not to the lip center. Puckering, the healthy corner moves in and pushes the lips
  across, so the weak corner moves out; against the lip center the weak side looked stronger
  (37% "right side weaker" for a left palsy). Against the midline the same reps read left weaker.
- `noseWrinkle` now reads the nostril's height under the eye line (new signal `towardEyeLine`), which
  squinting doesn't move, with thresholds raised to 0.02 / 0.04 eye spans. The old 0.012 sat at about
  twice the point noise, so noise counted as reps (78–94% for a nose that barely moved).
- `FaceFrame.isHandOverFace`, `FaceRep.assisted` and `FaceEvent.handOverFaceChanged`: a rep done
  with a hand over the face (the patient helping the weak side, as the physio's sheet asks) counts but
  is marked assisted and left out of `averageSymmetry`. Providers that can't tell leave it false.
- `Face.axes(in:)`: the face's own axes (midline and eye line, in eye spans) for point measures.
- Movement ids don't change; saved sessions keep their meaning.

## 0.7.0 · 2026-12-05

Facial movements, for facial physio (Bell's palsy). Same API and thresholds as KinesiaMotion for Android 0.5.0.

- `FaceFrame`: one frame of a face (MediaPipe Face Mesh points by index, ARKit/MediaPipe blendshapes),
  sides as the patient's. `swappingSides()` for detectors that see a mirror image.
- `FaceProvider`: a stream of face frames, like `PoseProvider` for the body.
- `FaceLibrary`: the five Sunnybrook movements (`browRaise`, `eyeClosure`, `smile`, `noseWrinkle`,
  `lipPucker`). Brows, eyes and smile read blendshapes; nose and lips read point distances, because
  MediaPipe's `noseSneer` stays near 0.
- `FaceEngine`: learns the patient's rest, measures each side as a change from it, counts each movement
  and reports a `FaceRep` with both peaks, the symmetry (weaker ÷ stronger) and the weaker side. Frames
  with the head turned or tilted are skipped (`headTurnChanged`): turning faked asymmetry on video.
- Checked on a device recording: normal smiles 96–100%, one-sided smiles 35–53%, brows 97%.

## 0.6.1 · 2026-12-05

Fix: a rep seen on only a few frames counted, even with the elbow raised. Same rules as KinesiaMotion for Android 0.4.1.

- A rep now counts only when the joints were in view for it: at least `minimumFramesPerRep` frames (5),
  no stretch longer than `maximumGap` (0.5 s) without them, and at least `minimumClearShare` (30%) of its
  frames seen clearly (weakest joint confidence ≥ `clearConfidence`, 0.5). Otherwise it is rejected
  with `Rep.lostTracking` set and no faults, so the app can say it couldn't see the patient.
- Seen on device: elbow flexion in side view with the arm overhead. Vision lost the shoulder and elbow
  on most frames and a 3-frame rep counted; the raised elbow was hidden in the gaps.

## 0.6.0 · 2026-11-12

Four new exercises, twelve in all. Same ids and thresholds as KinesiaMotion for Android 0.4.0.

- `shoulderExtension` (`shoulder.extension`): straight arm back, side view. Target 50°.
- `hipExtensionStanding` (`hip.extension.standing`): straight leg back, side view. Target 20°.
- `trunkFlexion` (`trunk.flexion`): forward bend, side view, region `back`. Reads the trunk's lean
  from vertical (shoulder over hip), which adds lumbar and hip flexion. Target 70°.
- `trunkLateralFlexion` (`trunk.lateralFlexion`): side bend, front view, region `back`. Reads the
  midline (neck to root) against vertical; run once per side. Target 30°.
- Extensions read the same angle as the matching flexion, which has no direction: the app tells the
  patient which way to move.
- `KinesiaValidate` accepts `hombro-extension`, `cadera-extension`, `tronco-flexion` and `tronco-lateral`.

## 0.5.4 · 2026-11-07

Fix: 3D points with the front camera now cover the whole arm.

- The 3D joints take their side from Vision's names. With 3D running on the un-mirrored image they
  are already the patient's; matching by position in the image found only a few joints on device.
- With `world: true`, `VisionPoseProvider` captures at 720p: at VGA, Vision's 3D model kept losing
  the person ("2D Pose estimation failed").

## 0.5.3 · 2026-11-06

Fix: 3D points with the front camera, for real this time.

- Vision's 3D body pose fails on mirrored orientations ("Unable to run HumanBodyPose3D pipeline",
  a NaN crop and a 0 × 0 buffer inside Vision). `VisionPoseProvider` now runs it on the un-mirrored
  image and matches each 3D joint back to the mirrored 2D image.
- If 3D still fails 60 frames in a row, `VisionPoseProvider` stops asking for it and poses stay 2D,
  so a device or camera that can't run it doesn't pay for it on every frame.

## 0.5.2 · 2026-11-06

Fix: Vision's 3D body pose failed on every live camera frame ("Unable to run HumanBodyPose3D pipeline").

- With `world: true`, `VisionPoseProvider` asks the camera for BGRA frames, and `VideoPoseProvider`
  reads videos as BGRA. The 3D pipeline couldn't convert the default YUV frames.
- Vision reads each live frame from its pixel buffer instead of the sample buffer.

## 0.5.1 · 2026-11-06

Fix: 3D points with the front camera.

- Each Vision 3D joint now goes to the 2D joint it lands on in the image, instead of trusting its
  left/right name. With the mirrored front camera and only one arm in view, the active arm's 3D points
  could be dropped, so measures stayed in 2D.
- When Vision can't place the camera, positions fall back to the body's own space (same angles).
- The 3D request runs apart from the 2D one, and the Xcode console says why 3D points are or aren't
  arriving (subsystem `one.kinesia.motion`, category `vision3d`), once per change.

## 0.5.0 · 2026-11-06

Choose 2D or 3D.

- `MotionSession(space:)` and `MotionSession.space`: `.image` always measures in 2D, `.world` always in 3D
  (needs a provider with `world: true`), nil (default) uses 3D whenever the pose has it. It can change live.
- `RepEngine.space` does the same without a session; form rules follow it too.

## 0.4.0 · 2026-11-06

3D measurement, opt-in.

- `Pose.world`: optional 3D positions (meters, y up) for the joints in `points`. `pose.imageOnly` drops them.
- `Measure.value(in:side:)` measures in 3D when every joint it needs has a world point, and on the
  image otherwise. `imageValue`, `worldValue` and `value(in:side:space:)` with `MeasureSpace` force one space.
- `VisionPoseProvider(world: true)` and `VideoPoseProvider(world: true)` also run Vision's 3D body pose
  (`VNDetectHumanBodyPose3DRequest`). Off by default, so nothing changes for existing apps.
- `kinesia-validate` measures every video in 2D and 3D and writes `resultados.csv` and `resultados-3d.csv`.

## 0.3.0 · 2026-10-25

- `kinesia-validate` (development tool): `swift run kinesia-validate mediciones.csv` reads each trial's
  video with `VideoPoseProvider`, takes the angle at the end of the range and compares it with the
  goniometer reading. Per exercise and side it reports mean absolute error, bias, worst error, share
  within ±5° and pass/fail, and writes `resultados.csv`.
- `Validation/` has the CSV template and the recording instructions for the pilot.
- No changes to the `KinesiaMotion` or `KinesiaMotionVision` APIs.

## 0.2.0 · 2026-10-24

- `VideoPoseProvider` (KinesiaMotionVision): poses from a video file with the same Vision body pose
  as the live camera, on iOS and macOS. `readAll()` returns every pose at once.
- `VisionPoseProvider` and `VideoPoseProvider` share the Vision → `Pose` conversion.

## 0.1.0 · 2026-10-24

First stable release, used by the Kinesia patient app.

### Measurement
- `Pose`, `Joint` and `BodySide`, with per-joint confidence and the camera image size.
- `Measure` and `Geometry`: joint angles from three landmarks, and segment angles against the vertical.
- `LandmarkRef` with JSON support, so exercises can be described as data.

### Exercises
- `ExerciseDefinition` and `FormRule`: a rep with a compensation doesn't count.
- `RepEngine` with hysteresis, the peak of each rep and form checking.
- Hold exercises: a rep counts once the position is held and steady.
- `ExerciseLibrary`: elbow flexion, knee flexion (standing and seated), shoulder flexion and abduction,
  hip flexion and abduction, ankle dorsiflexion (lunge) and neck side bend.

### Sessions
- `MotionSession` with snapshots, events, visibility and the first measurement (baseline).
- Measurement quality: setup check before starting, per-rep metrics and confidence.

### Input
- `PoseProvider` and `RecordedPoseProvider` for tests and replays.
- `KinesiaMotionVision`: `VisionPoseProvider` on Apple Vision, mirroring the selfie camera.

### Notes
- Renamed from KinetiaMotion to KinesiaMotion in 0.1.0-alpha.6.
- Angle accuracy against a goniometer (target ±5°) has not been validated yet; that happens in the pilot.

# Notes for source baseline #19 (17 original clips)

# Oath of Iron — hero animation notes

The original 57-bone humanoid source from the innkeeper is reused only as a compatible anatomical rig. All 17 hero animation clips are independently authored procedural poses sampled at 30 Hz in Blender. They are **not motion capture**. Joint names retain the Godot humanoid mapping; animation uses offline analytic two-bone IK for arm and leg reach and bounded wrist rotations. No procedural IK or constraints are required in Godot.

## Build
`from hero_animations import build_hero_animations; actions = build_hero_animations(rig)`

The function archives the original conflicting innkeeper actions as `InnkeeperSource.*` (fake user retained) and replaces the NLA tracks on the working hero rig. It does not open or save the original source blend. Export with `export_animations=True, export_animation_mode="NLA_TRACKS", export_force_sampling=True`. This yields exactly the 17 hero clips; archived source actions do not become exported hero tracks.

## Gameplay calibration
All four locomotion cycles are **in-place**. The ankle in the support phase moves backwards at the nominal world-space horizontal speed; root translation stays zero; the movement controller owns the body and collision translation. The hero armature's 1.83/1.78 object scale is compensated by dividing desired world speed by the armature scale when computing the local stride. This preserves ground speed after the model scale; nonuniform scale is not supported precisely.

| Clip | Speed (m/s) | Actual cycle at 30 Hz |
|---|---:|---:|
| Walk | 1.55 | 31/30 s |
| Run | 3.35 | 22/30 s |
| Sprint | 4.65 | 20/30 s |
| Crouch_Walk | 0.90 | 35/30 s |

Use playback speed = actual forward speed / clip nominal speed for a single cycle; during blends synchronize gait phases where possible. Starting NLA at frame zero avoids an importer-held extra frame at the loop boundary. Turn_Left/Right are anticipatory zero-net-yaw gestures; controller owns yaw. Stop, Interact, Talk, and combat actions do not move the gameplay root.

Loop: Idle, Walk, Run, Sprint, Crouch, Crouch_Walk, Combat_Idle, Talk.
One-shot: Turn_Left, Turn_Right, Stop, Attack, Block, Dodge, Interact, Draw, Sheathe.
Draw enters combat pose; Sheathe returns to idle. Attack/Block/Dodge begin and return to combat pose.

## Verification
- Sampled 91 poses per clip on the actual 57-joint rig: normalized finite rotations; solver preserved limb lengths to below 1e-5 m.
- Sampled planted ankle targets reached to < 1e-5 m in the solver; all looping clip endpoint joint deltas < 1e-4 m.
- Blender glTF NLA export on Hero-base.blend copy with a one-triangle verification skin includes exactly 17 names, no archived innkeeper tracks; all 4 gait durations start 0 and matched values above.
- Godot 4.8 headless imported and played all 17 exact names with finite sampled Head transforms on the verification skin; actual final visible hero mesh should also be tested in engine.
- Blender previews at Walk/Run/Sprint/Crouch_Walk/Attack/Block phases demonstrate actual mesh poses.

## Honest scope
The solver validates contact geometry and joint lengths; it does not prove perfect animation transitions or eliminate every possible visual foot slide on slopes, variable frame rates, or side/backpedal blends. A game foot-ground IK layer and slope/obstacle logic would be a later enhancement. Combat/interaction motion is a base pose library, not completed hit detection, timing, combat system, or attached weapon animation. It needs actual hilt matching, physical prop/collision tests, and additional polish. Facial Talk includes authored jaw motion, not audio-matched lipsync. Cloth may require pose-specific correction at deep bends and around layered sleeves.

## Hero v2 — neutral stance
Rebuilt idle pose using anatomically balanced hip/ankle base. Measured knees from real Godot bone transforms 7.2128°–7.3272° in idle. Cyclic locomotion action positions are unchanged versus previous authored library. Look modifiers introduce only small conjugate eye saccades at visible LOD0, procedural blink uses existing morph controls; text-dialogue visemes are not voice lip sync.


Current #21: additional eight directional cycles and two authored transition clips, shared phase library and runtime IK. See MOTION_NOTES_RU.md and README_RU.md.

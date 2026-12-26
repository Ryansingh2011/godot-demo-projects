# Apex 60 — Optimised Low-Poly 3D Racing Game (Godot 4)

A lightweight, locked-60-FPS 3D arcade circuit racer built specifically for the **iQOO Z6 44W (4G AMOLED)**:
- **SoC / GPU:** Snapdragon 680 / Adreno 610
- **RAM:** 6 GB
- **Display:** 2400×1080 (20:9), 60 Hz AMOLED
- **OS:** Android 14

## Optimisations Applied

| Area | Setting / Technique | Why It Helps Adreno 610 |
| --- | --- | --- |
| **Renderer** | `gl_compatibility` (GLES3) on desktop & mobile | Lowest shader ALU & driver overhead on Adreno 610 |
| **Dynamic Shadows** | Disabled (`shadow_enabled = false`, shadow atlases `= 0`) | Avoids expensive shadow-map passes & fill-rate hit |
| **Contact Grounding** | Soft radial **blob shadows** (`64×64` unshaded quad) | Grounds every car at nearly zero GPU cost |
| **Post-Processing** | No Glow/Bloom, SSAO, SSIL, SSR, Volumetric Fog, DoF; `TONE_MAPPER_LINEAR` | Zero full-screen post passes per frame |
| **Shading & AO** | `SHADING_MODE_PER_VERTEX`, `SPECULAR_DISABLED`, baked vertex AO gradients | Minimal fragment shader work on tile-based GPU |
| **Draw Calls** | Merged track `ArrayMesh` + `MultiMeshInstance3D` (trees, lamps, signs, grandstands) | Ultra-low draw call count (~20–25 total) |
| **Lighting** | 1 shadowless `DirectionalLight3D` + unshaded fake lamp bulbs | 0 dynamic Omni/Spot lights |
| **Resolution Scaling** | `scaling_3d/scale.mobile = 0.85` (live `0.75× / 0.85× / 1.0×` toggle in Pause menu) | Cuts 3D fill-rate ~28% while keeping 2D HUD razor-sharp at 2400×1080 |
| **Anti-Aliasing** | `msaa_3d = 0`, `screen_space_aa = 0` | Eliminates MSAA resolve bandwidth penalty |
| **Textures / Audio** | ETC2/ASTC enabled; zero external heavy textures/audio (procedural PCM `AudioStreamWAV`) | Tiny APK size & minimal RAM footprint |
| **Frame Pacing** | `max_fps = 60`, VSync On, `physics_ticks_per_second = 60` | Clean 1:1 lock to 60 Hz panel, no wasted CPU ticks |
| **Physics** | Custom deterministic spline arcade controller (no `VehicleBody3D`) | <0.5 ms CPU cost & crisp touch handling |

## Features
- Flowing ~990 m procedural Catmull-Rom circuit with elevation hills, rumble kerbs, corner chevron boards, grandstands, and 4 animated cyan boost pads
- 4-car race (player + 3 rubber-banded spline AI rivals) with checkpoint-validated 3-lap counting
- Arcade drift-to-charge-nitro mechanic, car paint selector (`Solar`, `Cyan`, `Lime`), and persistent best lap (`user://apex60_save.cfg`)
- Live FPS / frame-time / render-scale telemetry pill
- Responsive **20:9 multi-touch controls** with notch/safe-area margins, independent finger-index tracking, slide-steering (`◀` / `▶`), and optional **Auto-Gas** toggle
- Desktop keyboard support: `WASD` / Arrow keys, `Space` (Drift), `Shift` / `E` (Nitro), `P` / `Esc` (Pause), `R` (Restart)

## Project Layout
- `project.godot` — GLES3, zero-shadow, 60 FPS, 20:9 landscape configuration
- `export_presets.cfg` — Ready-to-export Android 14 (`arm64-v8a`, API 34, immersive sensor-landscape) preset
- `main.tscn` & `scripts/main.gd` — Game loop, camera rig, world environment, save/load
- `scripts/track_data.gd` — Closed Catmull-Rom spline, arc-length resampling, boost pads, spatial queries
- `scripts/track_builder.gd` — Vertex-colored low-poly track, sky dome, and `MultiMeshInstance3D` environment
- `scripts/car_mesh_builder.gd` — Procedural sports coupe mesh, wheels, brake lights, nitro cones, blob shadow
- `scripts/car_controller.gd` — Arcade physics, drifting, barrier bounce, AI driver, checkpoints
- `scripts/touch_controls.gd` — Multi-touch 20:9 overlay with safe-area padding & slide-steer
- `scripts/minimap.gd` — Single-pass CanvasItem minimap
- `scripts/hud.gd` — AMOLED HUD, title overlay, pause menu with render-scale selector, finish screen
- `scripts/audio_synth.gd` — Zero-asset procedural engine & SFX synthesizer

## Exporting to iQOO Z6 44W (Android 14)
1. Open `3d/apex60_racer/project.godot` in **Godot 4.7+** (with Android Export Templates installed).
2. Go to **Project → Export → Android (iQOO Z6 44W)**.
3. Click **Export Project** to build `build/apex60_racer.apk` (`arm64-v8a`, GLES3).
4. Install via `adb install -r build/apex60_racer.apk`.
5. Use the Pause menu's **0.75× / 0.85× / 1.0×** render-scale buttons and live FPS pill to verify a locked 60 FPS.

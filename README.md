# AegisCore 3D — Godot 4.7.2 (Mobile-Tuned Side-by-Side Edition)

A lightweight, 100% procedural **Godot 4.7.2 3D** orbital tower defense (*The Tower* hybrid), engineered specifically for **60 FPS on budget ₹10K Android devices** using `gl_compatibility` (GLES3), Structure-of-Arrays (SoA) pooled GDScript simulation, and `MultiMeshInstance3D` instanced rendering (**13 max 3D draw calls** under full 250-enemy Wave 30+ sieges).

## Key Features
- **Budget-Android 60 FPS Tuning (`project.godot`):**
  - `gl_compatibility` renderer on desktop & mobile (`480×854` portrait `canvas_items` + `keep_width`).
  - Zero shadow maps, zero external textures/models — 100% procedural meshes + baked 512×512 OLED tactical grid texture.
  - **Quality Presets (`Low / Med / High`)** + **OLED Low-Power Dimmer Mode** (`Engine.max_fps = 15`, `#000000` background, dimmed unshaded minimal-glow palette).
- **Pure GDScript Pooled Simulation (`scripts/defense_engine.gd`):**
  - Zero-allocation SoA pools (`250` active enemies, `300` projectiles, `200` hit-sparks).
  - Fixed `60 Hz` step cleanly scaled by `1× / 2× / 3.5×`.
  - **5 Core Archetypes + Protector:** *Scout*, *Dart*, *Artillery*, *Bastion*, *Warden Boss* (every 10 waves), and *Protector* (radiates 40% damage-reduction shield aura).
  - **Dual Economy:** In-run Cash (`$`) across **Offense / Defense / Utility** tabs + persistent **Workshop Coins** saved to `user://aegiscore_save.json`.
  - **Deterministic Offline Run Simulator (`+30m Offline Test`):** Wave-by-wave deterministic simulation with 12h cap clamping and Free Upgrade % procs.
- **Ultra-Fast 3D Renderer (`scripts/aegis_renderer_3d.gd`):**
  - Angled portrait orbital `Camera3D`, articulated 3D AegisCore turret (counter-rotating gyro rings, twin recoiling railgun barrels, pulsing translucent shield dome), and `MultiMeshInstance3D` (`use_colors = true`) for all geometric polyhedra, Protector aura domes, laser bolts, and hit-sparks (**13 max 3D draw calls**).
- **Live Benchmark HUD (`scripts/main.gd`) & Procedural Audio (`scripts/audio_synth.gd`):**
  - Real-time **FPS**, **Frame ms**, **Draw Calls** (`Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME`), **3D Draw Calls**, **Active 3D Enemies**, and **Sim ms**.
  - Procedural `AudioStreamGenerator` pulse SFX with mute toggle.

## Running & Benchmarking

### Open & Play in Godot 4.7.2
```powershell
Godot_v4.7.2-stable_win64_console.exe --path .
```

### Run Headless Verification & 250-Enemy Stress Benchmark
```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/benchmark.gd
```

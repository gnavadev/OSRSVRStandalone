# Project Gielinor VR — Lumbridge + Woodcutting MVP (Godot 4.7)

An Old School RuneScape (OSRS) 1-to-1 VR prototype built in **Godot 4.7** (Mobile Vulkan) for **Meta Quest 3**, **Valve Steam Frame**, and **Normal Desktop View (Keyboard + Mouse Fallback)**.

## Features Implemented (Phase 1 MVP: Modules 0–5)

1. **Calibrated Lumbridge (`50_50` / Region `12850`) World (`1.20 m / tile`)**:
   - Full `64 × 64` tile Lumbridge map square (`76.8 m × 76.8 m`) with baked OSRS 16-bit HSL (`6-3-7`) to sRGB faceted vertex colors and half-Lambert directional sun shader (`res://shaders/osrs_vertex_lit.gdshader`).
   - Landmarks: **Lumbridge Castle Courtyard**, **3-Floor Castle Keep** with walkable staircases up to the **3rd-Floor Rooftop Bank**, **Bob's Brilliant Axes** (with interactive Axe Display Pedestals), **Lumbridge General Store**, **River Lum**, **Lumbridge Bridge**, roads, fences, and **25 interactive trees** (14 Normal, 6 Oak, 5 Willow).
2. **Deterministic `0.600 s` Tick Engine & Tick-Paced Readiness Bar**:
   - Pure headless-testable simulation layer (`res://src/sim/`) strictly decoupled from VR/Desktop presentation (`res://src/vr/`).
   - Smooth 72–144 Hz luminous **Diegetic Readiness Collar Ring** on the axe head (`4` ticks = `2.4 s` woodcutting cycle) with velocity (`>= 1.8 m/s`) & arc (`>= 25°`) swing validation, **150 ms Early-Swing Input Buffer**, and **Active Swing / Rhythm Assist** anti-fatigue mode toggle.
3. **1-to-1 OSRS Core Math & Forestry Woodcutting**:
   - Exact OSRS Levels `1–99` XP table (floating-point internal XP, floored UI display), January 2025 Run Energy Rebalance drain/regen formulas, and `/256` linear interpolation chop rates externalized in `res://data/woodcutting_rates.json`.
   - Post-June 2023 **Forestry** tree timers: Normal single-log instant depletion, Oak `45`-tick & Willow `50`-tick countdowns starting on first log, `1 tick/tick` regeneration when all choppers stop, stump `.glb` swapping, and deterministic respawns.
4. **Non-Invasive Diegetic UI (Zero Permanent HUD)**:
   - **28-Slot Diegetic 3D Leather Satchel**: Torso-locked `4 × 7` spatial grid displaying rotating miniature 3D `.glb` item meshes (axes, logs, coins) supporting wield, holster, drop-to-ground, and ground pickup.
   - **Flip-Wrist Rune Bracer**: OpenXR Composition Layer (`OpenXRCompositionLayerQuad`) with automatic 3D `SubViewport` quad fallback in Normal Desktop View—featuring Hitpoints, Run Energy toggle, Combat Style, Readiness Mode, full OSRS Skills grid, `1.60 m` Eye-Height Calibration, True Tile outline toggle, and `user://save_profile.json` persistence.

---

## Controls

### Normal Desktop View (No VR Connected)
- **`W / A / S / D` or Arrow Keys**: Smooth walk (`2.00 m/s`) / run (`4.00 m/s`)
- **Hold Right Mouse Button + Move Mouse** *(or press `M` to lock FPS cursor, `Q / E` to snap-turn)*: Look / rotate camera
- **Left-Click** *(or `Space`)*: Draw starter Bronze Axe & swing physically through tree trunks (also clicks 3D Satchel slots, Wrist Bracer buttons, Ground Items, and Bob's Axe Pedestals)
- **`Tab` or `I`**: Open / close the **28-Slot 3D Leather Satchel**
- **Right-Click or `G` on hovered Satchel slot**: Drop logs/items onto the ground tile
- **`C`**: Flip up / lower the **Left-Wrist Rune Bracer** (click orbs & `[Status Orbs]`, `[Skills]`, `[VR / Save]` tabs directly!)
- **`R`**: Toggle Run / Walk
- **`F`**: Toggle **Active Swing** vs **Rhythm Assist** woodcutting mode
- **`1`**: Quick-draw or holster best unlocked axe
- **Hold & Release `T`**: Comfort arc-teleport onto walkable `1.20 m` OSRS tiles

### OpenXR 1.1 VR (Meta Quest 3 & Valve Steam Frame)
- **Left Thumbstick**: Smooth locomotion (`2.0 / 4.0 m/s`)
- **Right Thumbstick Left/Right**: Snap-turn (`45° / 30°`) or smooth turn
- **Right Thumbstick Forward**: Walkable-tile comfort arc-teleport
- **Left `Y` (or Grip at Left Shoulder / Left Hip)**: Summon / dismiss 28-Slot 3D Satchel
- **Turn Left Inner Wrist Toward Eyes**: Activate Flip-Wrist Rune Bracer (poke with right index finger or right trigger)
- **Left `X`**: Toggle Run / Walk
- **Right `A` / `B`**: Cycle Combat Style / Trigger Dragon & Crystal Axe `+3` WC Special Attack
- **Physical Swing with Right Axe**: Chop tree when Readiness Collar Ring glows amber-gold (or within 150 ms buffer window)

---

## Asset Pipeline & Running Tests

```bash
# Regenerate all 22 OSRS 16-bit HSL .glb assets + Lumbridge 50_50.json
python3 tools/osrs_extract/osrs_extract.py

# Run deterministic headless simulation unit tests (89 assertions)
godot --headless --path . -s res://tests/run_sim_tests.gd

# Run live normal-view 3D scene + simulation verification
godot --path . res://tests/test_runner.tscn
```

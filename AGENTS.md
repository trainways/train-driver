# AGENTS.md — guidance for AI coding agents working on Train Driver

Train Driver is a deliberately **small** Godot 4.x game: one closed rail
loop, drive-and-deliver gameplay, using the model library from
*Little Railway Worlds* (`../trainworld`). Its sibling project has the full
conventions document; this one keeps the spirit, minus the scale.

## Non-negotiables

1. **Godot 4.x, GDScript only.** No C#, no external runtime dependencies.
2. **Compatibility renderer.** No shadows, no post-processing, plain
   coloured `StandardMaterial3D`s. Target 30 FPS on a Surface Pro 5.
3. **Touch-first.** Big targets, minimal reading, mouse emulates touch.
   Keyboard is a fallback, never a requirement.
4. **Offline-only.** No network calls of any kind.
5. **Original content.** Never copy copyrighted characters/names/assets.
6. **Data-driven.** Line shape, stations, props, locomotive stats, fares,
   liveries and prices live in `data/*.json` — not in scripts.
7. **The curve is the truth.** Track, stations, trains and scatter all
   derive from `LineCurve` arc lengths. Never store positions that can
   drift from it.

## Architecture rules

- **Pure logic stays pure.** `LineCurve`, `TrainSim`, `StationLogic`,
  `WorldScatter`, `ModelUtil` are RefCounted/script classes with no scene
  tree dependency — they must stay headless-testable.
- **Main owns the frame order**: inputs → `Train.step` → station ticks →
  camera → HUD/save. Don't add `_process` to gameplay nodes; drive them
  from Main.
- **HUD is dumb.** Main pushes payload dictionaries; HUD emits intent via
  signals. Never reach across that boundary.
- **Small scripts.** Split anything past ~300 lines.

## Testing expectations

Every gameplay-affecting change must keep `godot --headless -s
tests/smoke_test.gd` green, and ideally extend it: curve geometry, station
grading/payouts, transfer capacities, economy caps and save sanitising,
track tessellation, model auto-fit.

## Workflow

```bash
godot --headless --import                  # after adding/changing assets or data
godot --headless -s tests/smoke_test.gd    # must pass
godot --headless -s tools/inspect_models.gd # when tuning model fits
xvfb-run -a -s "-screen 0 1280x854x24" godot --path . &   # visual check
```

Tune visuals with screenshots (`import -window root shot.png`), then bake
the findings into `data/*.json` (fit lengths, rotations, chimney offset).
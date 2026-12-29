# Train Driver

![Train Driver in action](docs/preview.png)

A tiny, touch-first **drive-and-deliver** railway game for Godot 4.x — a
deliberately simpler sibling of *Little Railway Worlds* (`../trainworld`),
built from the same Meshy-generated model library.

No building, no terrain editing, no junctions: one pretty closed loop, four
stations, and the joy of stopping exactly on the white line.

## Gameplay loop

1. Hold **GAS** to roll out of the platform.
2. Watch your speed and **BRAKE** early — aim to stop on the **white stop
   line** beside the platform.
3. A good stop grades **Perfect / Good / OK**; passengers bound for that
   station alight and pay coins (better stops pay more). Waiting passengers
   board up to your coaches' capacity.
4. At **Stone Pit Sidings** (freight yard) unload crates and load new ones.
5. Spend coins in the **SHOP**: paint liveries, extra coaches/wagons and
   Rosie the pink diesel (faster, but she costs coins).
6. Progress saves automatically to `user://train_driver_save.json`.

## Controls

| Action | Touch | Keyboard |
|---|---|---|
| Gas | hold green **GAS** pedal | `W` / `↑` |
| Brake | hold red **BRAKE** pedal | `S` / `↓` / `Space` |
| Whistle | **TOOT** button | `H` |
| Camera (chase/close/top) | **CAM** button | `C` |
| Shop | **SHOP** button | — |

Touch-first: mouse emulates touch; every control is a large target.

## Running

```bash
godot --path .                       # play (or open in the editor, F5)
godot --headless --import            # (re)import assets
godot --headless -s tests/smoke_test.gd    # headless test suite
godot --headless -s tools/inspect_models.gd # model size/orientation report
```

Screenshot on a machine without a display:

```bash
xvfb-run -a -s "-screen 0 1280x854x24" godot --path . &
sleep 6 && import -window root shot.png
```


## Downloads & releases

Tagged builds are produced by GitHub Actions (`.github/workflows/release.yml`):
push a tag like `v0.1.0` and a GitHub Release appears with ready-to-play
downloads:

- `train-driver-linux-x86_64.zip` — single-file Linux build (`chmod +x`, run)
- `train-driver-windows-x86_64.zip` — Windows build (run `train-driver.exe`)

Manual runs from the Actions tab upload the same zips as workflow artefacts
without publishing a release. Export settings live in `export_presets.cfg`
(Godot 4.8, GL Compatibility renderer, PCK embedded in the executable).

Build the same artefacts locally with the installed export templates:

```bash
tools/build_release.sh     # writes dist/train-driver-*.zip
```

## Architecture (the simple version)

- **One curve is the world.** `LineCurve` (Catmull-Rom through
  `data/line.json` points) is the single source of truth: track mesh,
  stations, trains and scenery all derive arc-length positions from it.
- **Trains are scalar sims.** `TrainSim` integrates speed along the curve;
  `Train` places locomotive + coupled cars at fixed arc-length offsets
  ("string" following). No physics engine.
- **Stations are state machines.** `StationLogic` handles stop detection,
  grading and passenger/cargo transfer — pure and headless-testable.
- **Everything is data-driven.** Line shape, station list, buildings,
  scatter seed, locomotive stats, fares, liveries and coach prices live in
  `data/*.json`.
- **Models auto-fit.** `ModelUtil` measures each imported scene's AABB and
  scales/re-centres it to a target world size, so wildly different native
  scales (Meshy GLBs vs baked-transform FBX) just work. Conventions match
  Little Railway Worlds: forward is **-Z**, models sit on rails at y≈0.2.
- **Main orchestrates the frame** in a fixed order (inputs → sim → stations
  → camera → HUD/save); nothing runs hidden per-frame logic.

## Project layout

```text
train-driver/
├── data/           # line.json, locomotives.json, economy.json
├── scenes/         # Main.tscn (root; world is built in code from data)
├── scripts/
│   ├── core/       # main.gd, model_util.gd
│   ├── line/       # line_curve.gd, track_builder.gd, world_scatter.gd
│   ├── train/      # train_sim.gd, train.gd
│   ├── stations/   # station_logic.gd, station.gd
│   ├── economy/    # economy.gd
│   ├── camera/     # chase_camera.gd
│   └── ui/         # hud.gd
├── tests/          # smoke_test.gd (headless)
├── tools/          # inspect_models.gd
└── assets/models/  # copied from ../trainworld/assets/models
```

## Assets

All 3D models are the original Meshy-generated assets from
*Little Railway Worlds* (copied under `assets/models/`). Keep everything
original — no copyrightedThomas-style names, models or stories.# train-driver

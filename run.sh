#!/usr/bin/env bash
# Train Driver — live session launcher.
#
# Hardware rendering ALWAYS: never pass LIBGL_ALWAYS_SOFTWARE here. A previous
# workflow leaked that flag into desktop sessions and pinned the game onto
# CPU rasterisation (~14fps on an Iris Plus instead of the 60 cap).
# Set MINITRAINS_FPS=1 to print frames-per-second into the log every 5s.
# Set MINITRAINS_REMOTE=1 when playing through a remote desktop (RDP etc.):
# caps at 30fps, renders at 960x640 internally and drops drifting clouds —
# the encoder, not the GPU, is the ceiling on those links.
cd "$(dirname "$0")" || exit 1
if [ -n "${MINITRAINS_FPS}" ]; then
	export MINITRAINS_FPS
fi
exec godot --path .
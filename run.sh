#!/usr/bin/env bash
# Mini Trains — live session launcher.
#
# Hardware rendering ALWAYS: never pass LIBGL_ALWAYS_SOFTWARE here. A previous
# workflow leaked that flag into desktop sessions and pinned the game onto
# CPU rasterisation (~14fps on an Iris Plus instead of the 60 cap).
# Set MINITRAINS_FPS=1 to print frames-per-second into the log every 5s.
cd "$(dirname "$0")" || exit 1
if [ -n "${MINITRAINS_FPS}" ]; then
	export MINITRAINS_FPS
fi
exec godot --path .
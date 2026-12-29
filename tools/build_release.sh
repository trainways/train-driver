#!/usr/bin/env bash
# Build downloadable Train Driver artefacts locally.
#
#   tools/build_release.sh            # export what the installed templates allow
#   GODOT=/path/to/godot tools/build_release.sh
#
# Outputs zips into dist/ (Linux + Windows when the export template exists).
# GitHub Actions (.github/workflows/release.yml) does the same on every tag.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "Godot binary not found (set GODOT=/path/to/godot)" >&2
	exit 1
fi

VER="$("$GODOT" --version | head -1)"            # e.g. 4.8.stable.official.6b1d9928d
TEMPLATE_DIR="$HOME/.local/share/godot/export_templates/${VER%.official*}"
mkdir -p dist build

echo "== import"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

echo "== smoke tests"
"$GODOT" --headless --path . -s tests/smoke_test.gd | tail -1

have_template() { [ -f "$TEMPLATE_DIR/$1" ]; }

if have_template linux_release.x86_64; then
	echo "== export Linux"
	mkdir -p build/linux
	"$GODOT" --headless --path . --export-release "Linux" build/linux/train-driver.x86_64 >/dev/null
	chmod +x build/linux/train-driver.x86_64
	cat > build/README-linux.txt <<'EOF'
Train Driver (Linux x86_64)
1. Make train-driver.x86_64 executable: chmod +x train-driver.x86_64
2. Run it: ./train-driver.x86_64
Requires OpenGL 3.3 (gl_compatibility renderer). Mouse/touch supported.
EOF
	rm -f dist/train-driver-linux-x86_64.zip
	zip -q -j dist/train-driver-linux-x86_64.zip build/linux/train-driver.x86_64 build/README-linux.txt
	rm -f build/README-linux.txt
else
	echo "!! Linux export template missing in $TEMPLATE_DIR — skipping Linux"
fi

if have_template windows_release_x86_64.exe; then
	echo "== export Windows"
	mkdir -p build/windows
	"$GODOT" --headless --path . --export-release "Windows Desktop" build/windows/train-driver.exe >/dev/null
	cat > build/README-windows.txt <<'EOF'
Train Driver (Windows x86_64)
1. Unzip the folder.
2. Run train-driver.exe
Requires OpenGL 3.3 (gl_compatibility renderer). Mouse/touch supported.
EOF
	rm -f dist/train-driver-windows-x86_64.zip
	zip -q -j dist/train-driver-windows-x86_64.zip build/windows/train-driver.exe build/README-windows.txt
	rm -f build/README-windows.txt
else
	echo "!! Windows export template missing in $TEMPLATE_DIR — skipping Windows"
fi

ls -lh dist/ 2>/dev/null || true

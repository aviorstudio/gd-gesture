#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
godot=${GODOT_BIN:-godot}
archive=${1:-$root/dist/@aviorstudio_gd-gesture.zip}
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/addons/@aviorstudio_gd-gesture" "$fixture/addons/lifecycle_controller" "$fixture/lifecycle"
(cd "$root" && akros package --verify-addon "$archive")
mkdir -p "$fixture/addons/@aviorstudio_gd-gesture"
unzip -q "$archive" -d "$fixture/addons/@aviorstudio_gd-gesture"
(cd "$root" && akros package --verify-addon "$archive" --installed "$fixture/addons/@aviorstudio_gd-gesture")
cp "$root/tests/lifecycle/smoke.gd" "$fixture/lifecycle/"
cp "$root/tests/lifecycle/controller/"* "$fixture/addons/lifecycle_controller/"
cat > "$fixture/project.godot" <<'EOF'
[application]
config/name="gd-gesture packaged lifecycle"

[editor_plugins]
enabled=PackedStringArray("res://addons/lifecycle_controller/plugin.cfg")

[rendering]
renderer/rendering_method="gl_compatibility"
EOF

run_test() {
  local sentinel=$1; shift
  local log="$fixture/command.log"
  if ! XDG_DATA_HOME="$fixture/data" XDG_CONFIG_HOME="$fixture/config" \
      timeout --kill-after=3s 30s "$@" >"$log" 2>&1; then
    cat "$log" >&2
    return 1
  fi
  cat "$log"
  python3 - "$log" "$sentinel" <<'PYTHON'
import re
import sys
from pathlib import Path

output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", Path(sys.argv[1]).read_text())
assert not re.search(r"(?m)(?:^|\s)(?:SCRIPT ERROR:|ERROR:|FAIL:)", output), "Unexpected native error"
assert output.splitlines().count(sys.argv[2]) == 1, "The lifecycle assertion did not run exactly once"
PYTHON
}

GD_GESTURE_PLUGIN_ENABLED=true run_test \
  "PASS gd-gesture set_plugin_enabled assertions=2" \
  "$godot" --headless --editor --path "$fixture"
# Restart the editor and prove the plugin/autoload can be enabled again from
# the installed bytes before exercising the runtime module.
GD_GESTURE_PLUGIN_ENABLED=true run_test \
  "PASS gd-gesture set_plugin_enabled assertions=2" \
  "$godot" --headless --editor --path "$fixture"
run_test "PASS gd-gesture packaged_smoke assertions=1" \
  "$godot" --headless --path "$fixture" --script "$fixture/lifecycle/smoke.gd"
test -s "$root/dist/playground/index.html"
test -s "$root/dist/playground/index.wasm"
GD_GESTURE_PLUGIN_ENABLED=false run_test \
  "PASS gd-gesture set_plugin_enabled assertions=1" \
  "$godot" --headless --editor --path "$fixture"
run_test "PASS gd-gesture lifecycle_cleanup assertions=2" \
  python3 - "$fixture/project.godot" <<'PY'
import pathlib, sys
project = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
assert "@aviorstudio_gd-gesture" not in project
assert "autoload/GdGesture" not in project
print("PASS gd-gesture lifecycle_cleanup assertions=2")
PY

# A consumer-owned singleton with the same name is never replaced or deleted.
consumer=$(mktemp -d)
trap 'rm -rf "$fixture" "$consumer"' EXIT
mkdir -p "$consumer/addons/@aviorstudio_gd-gesture" "$consumer/addons/lifecycle_controller"
unzip -q "$archive" -d "$consumer/addons/@aviorstudio_gd-gesture"
(cd "$root" && akros package --verify-addon "$archive" --installed "$consumer/addons/@aviorstudio_gd-gesture")
cp "$root/tests/lifecycle/controller/"* "$consumer/addons/lifecycle_controller/"
cat > "$consumer/consumer.gd" <<'EOF'
extends Node
EOF
cat > "$consumer/project.godot" <<'EOF'
[application]
config/name="gd-gesture consumer ownership"

[autoload]
GdGesture="*res://consumer.gd"

[editor_plugins]
enabled=PackedStringArray("res://addons/lifecycle_controller/plugin.cfg")

[rendering]
renderer/rendering_method="gl_compatibility"
EOF
GD_GESTURE_PLUGIN_ENABLED=true run_test \
  "PASS gd-gesture set_plugin_enabled assertions=2" \
  "$godot" --headless --editor --path "$consumer"
GD_GESTURE_PLUGIN_ENABLED=false run_test \
  "PASS gd-gesture set_plugin_enabled assertions=1" \
  "$godot" --headless --editor --path "$consumer"
run_test "PASS gd-gesture consumer_ownership assertions=1" \
  python3 - "$consumer/project.godot" <<'PY'
import pathlib, sys
project = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
assert 'GdGesture="*res://consumer.gd"' in project
print("PASS gd-gesture consumer_ownership assertions=1")
PY

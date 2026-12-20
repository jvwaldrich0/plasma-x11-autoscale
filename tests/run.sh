#!/usr/bin/env bash
# plasma-autoscale tests with mocked xrandr/kwriteconfig.  Usage: tests/run.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/bin/plasma-autoscale"
pass=0 fail=0

setup() {
  T=$(mktemp -d)
  export PATH="$ROOT/tests/shims:$PATH" HOME="$T" XDG_CONFIG_HOME="$T/cfg" XDG_CACHE_HOME="$T/cache"
  export CALLS="$T/calls" KCONF="$T/kconf" PLASMA_AUTOSCALE_CONFIG="$T/none" TRANSFORMS="" KREAD_VALUE=""
  : >"$CALLS"; : >"$KCONF"
  mkdir -p "$T/cache/plasma-autoscale"
}
login_as() { echo "$1" >"$T/cache/plasma-autoscale/login_scale"; }
fixture()  { export FIXTURE="$ROOT/tests/fixtures/$1.txt"; }

check() { # description, file, pattern (grep -E)
  if grep -qE -- "$3" "$2"; then pass=$((pass+1)); printf '  \e[32m✔\e[0m %s\n' "$1"
  else fail=$((fail+1)); printf '  \e[31m✘\e[0m %s\n     expected /%s/ in:\n' "$1" "$3"; sed 's/^/       /' "$2"; fi
}
check_empty() {
  if [[ ! -s $2 ]]; then pass=$((pass+1)); printf '  \e[32m✔\e[0m %s\n' "$1"
  else fail=$((fail+1)); printf '  \e[31m✘\e[0m %s (expected nothing)\n' "$1"; sed 's/^/       /' "$2"; fi
}

echo "login"
setup; fixture laptop; "$BIN" login >"$T/out" 2>/dev/null
check "laptop only → scale 1.0" "$KCONF" '^kdeglobals/KScreen/ScaleFactor=1.0$'
check "laptop only → 96 DPI" "$KCONF" 'forceFontDPI=96$'
check "exports QT_SCREEN_SCALE_FACTORS" "$T/out" "^export QT_SCREEN_SCALE_FACTORS='eDP-1-1=1.0;'"
check "Xft.dpi via xrdb" "$CALLS" 'xrdb -merge Xft.dpi: 96'
setup; fixture 4k-lid; "$BIN" login >"$T/out" 2>/dev/null
check "4K connected → scale 1.25" "$KCONF" '^kdeglobals/KScreen/ScaleFactor=1.25$'
check "4K connected → 120 DPI" "$KCONF" 'forceFontDPI=120$'
setup; fixture laptop; export PLASMA_AUTOSCALE_CONFIG="$T/conf"; echo 'SCALE_DEFAULT=1.1' >"$T/conf"
"$BIN" login >/dev/null 2>&1
check "honours SCALE_DEFAULT from config" "$KCONF" 'ScaleFactor=1.1$'
setup; fixture laptop; export PLASMA_AUTOSCALE_CONFIG="$T/conf"; echo 'SCALE_DEFAULT=abc' >"$T/conf"
"$BIN" login >/dev/null 2>&1
check "invalid config falls back to default" "$KCONF" 'ScaleFactor=1.0$'

echo "apply"
setup; fixture laptop; login_as 1.25; "$BIN" apply 2>/dev/null
check "4K login, laptop only → scale 1.25" "$CALLS" 'xrandr --output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 0x0'
check "notifies about compensation" "$CALLS" '^notify '
setup; fixture laptop; login_as 1.25; export TRANSFORMS="eDP-1-1=1.250000"; "$BIN" apply 2>/dev/null
check_empty "idempotent when already compensated" "$CALLS"
setup; fixture 4k-lid; login_as 1.0; "$BIN" apply 2>/dev/null
check "laptop login, 4K only → scale 0.8" "$CALLS" 'xrandr --output HDMI-0 --scale 0.8000x0.8000 --filter bilinear --pos 0x0'
setup; fixture 4k-lid; login_as 1.25; export TRANSFORMS="HDMI-0=0.800000"; "$BIN" apply 2>/dev/null
check "back to native → scale 1 nearest" "$CALLS" 'xrandr --output HDMI-0 --scale 1.0000x1.0000 --filter nearest --pos 0x0'
check "no notification when native" "$CALLS" '^xrandr'
grep -q '^notify' "$CALLS" && { fail=$((fail+1)); echo "  ✘ notified without need"; }
setup; fixture side-by-side; login_as 1.25; "$BIN" apply 2>/dev/null
check "side by side: laptop shrinks, 4K stays adjacent" "$CALLS" '--output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 0x0 --output HDMI-0 --scale 1.0000x1.0000 --filter nearest --pos 2400x0'
setup; fixture stacked; login_as 1.25; "$BIN" apply 2>/dev/null
check "stacked: laptop stays below the 4K" "$CALLS" '--output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 1200x2160'
setup; fixture laptop; login_as 1.25; "$BIN" apply -n >"$T/out" 2>/dev/null
check "dry run only prints" "$T/out" '^xrandr --output eDP-1-1'
check_empty "dry run does not call xrandr" "$CALLS"

echo "set / status --json"
setup; fixture laptop; login_as 1.25; export PLASMA_AUTOSCALE_CONFIG="$T/conf"; echo 'SCALE_DEFAULT=1.0' >"$T/conf"
"$BIN" set SCALE_DEFAULT 1.10 2>/dev/null
check "set replaces an existing key" "$T/conf" '^SCALE_DEFAULT=1.1$'
"$BIN" set NOTIFY 0 2>/dev/null
check "set appends a missing key" "$T/conf" '^NOTIFY=0$'
if "$BIN" set SCALE_HIDPI 9 2>/dev/null || "$BIN" set BOGUS 1 2>/dev/null; then
  fail=$((fail+1)); echo "  ✘ set accepted an invalid value"
else pass=$((pass+1)); printf '  \e[32m✔\e[0m set rejects invalid values\n'; fi
"$BIN" apply 2>/dev/null
check "apply picks up values from set" "$CALLS" 'xrandr --output eDP-1-1 --scale 1.1364x1.1364'
export TRANSFORMS="eDP-1-1=1.136400"
"$BIN" status --json >"$T/json" 2>/dev/null
if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["default_scale"]==1.1 and d["compensated"] and d["outputs"][0]["internal"]' "$T/json" 2>/dev/null; then
  pass=$((pass+1)); printf '  \e[32m✔\e[0m status --json is valid and correct\n'
else fail=$((fail+1)); echo "  ✘ status --json"; cat "$T/json"; fi

echo "installer"
setup; fixture laptop; export PLASMA_AUTOSCALE_BIN_DIR="$T/bin"
timeout 20 "$ROOT/install.sh" --no-start >"$T/out" 2>&1
check "finishes successfully" "$T/out" 'Done!'
find "$T" -printf "%f\n" >"$T/tree"
check "installs the binary" "$T/tree" '^plasma-autoscale$'
check "installs the login hook" "$T/tree" '^plasma-autoscale\.sh$'
command -v kpackagetool6 >/dev/null && check "installs the panel widget" "$T/tree" '^io\.github\.jvwaldrich0\.plasmaautoscale$'
check "installs the autostart entry" "$T/tree" '^plasma-autoscale\.desktop$'
check "autostart points at the binary" "$T/cfg/autostart/plasma-autoscale.desktop" "^Exec=.*$T/bin/plasma-autoscale\" watch"
XDG_SESSION_TYPE=none timeout 20 "$ROOT/install.sh" --uninstall >"$T/out" 2>&1
find "$T" -printf "%f\n" >"$T/tree"
if grep -qE '^(plasma-autoscale(\.sh|\.desktop)?|io\.github\.jvwaldrich0\.plasmaautoscale)$' "$T/tree"; then fail=$((fail+1)); echo "  ✘ uninstall left files behind"
else pass=$((pass+1)); printf '  \e[32m✔\e[0m uninstalls everything\n'; fi
unset PLASMA_AUTOSCALE_BIN_DIR

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))

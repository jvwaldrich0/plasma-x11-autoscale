#!/usr/bin/env bash
# plasma-autoscale installer (per-monitor scaling for KDE Plasma on X11).
#
#   ./install.sh              install for the current user (no sudo)
#   ./install.sh --uninstall  remove everything
#   ./install.sh --no-start   install without starting the watcher now
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${PLASMA_AUTOSCALE_BIN_DIR:-$HOME/.local/bin}"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE="${XDG_CACHE_HOME:-$HOME/.cache}/plasma-autoscale"

BIN="$BIN_DIR/plasma-autoscale"
ENV_HOOK="$CFG/plasma-workspace/env/plasma-autoscale.sh"
AUTOSTART="$CFG/autostart/plasma-autoscale.desktop"
CONF="$CFG/plasma-autoscale.conf"
PLASMOID_ID="io.github.jvwaldrich0.plasmaautoscale"
PLASMOID_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids"
kpkg() { kpackagetool6 -t Plasma/Applet --packageroot "$PLASMOID_ROOT" "$@"; }

bold=$'\e[1m'; green=$'\e[32m'; yellow=$'\e[33m'; red=$'\e[31m'; dim=$'\e[2m'; reset=$'\e[0m'
step() { printf '%s==>%s %s\n' "$bold$green" "$reset" "$*"; }
warn() { printf '%s!!%s  %s\n' "$bold$yellow" "$reset" "$*"; }
fail() { printf '%sxx%s  %s\n' "$bold$red" "$reset" "$*" >&2; exit 1; }

stop_watcher() {
  # only the watcher from this install path (its udevadm child exits on its own)
  pkill -u "$USER" -f "$BIN watch" 2>/dev/null || true
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -u "$USER" -f "$BIN watch" >/dev/null || return 0
    sleep 0.3
  done
}

do_uninstall() {
  step "Stopping the watcher"
  stop_watcher
  if [[ -x $BIN && ${XDG_SESSION_TYPE:-} == x11 ]]; then
    step "Removing the active compensation"
    "$BIN" reset 2>/dev/null || true
  fi
  step "Removing files"
  rm -fv "$BIN" "$ENV_HOOK" "$AUTOSTART"
  if command -v kpackagetool6 >/dev/null && [[ -d $PLASMOID_ROOT/$PLASMOID_ID ]]; then
    kpkg -r "$PLASMOID_ID" >/dev/null 2>&1 || rm -rf "${PLASMOID_ROOT:?}/$PLASMOID_ID"
    printf '   removed widget %s\n' "$PLASMOID_ID"
  fi
  rm -rf "$STATE"
  [[ -f $CONF ]] && warn "Kept your config at $CONF (delete it if you want)."
  [[ -d $CFG/plasma-autoscale-backup ]] && \
    warn "The backup of your original KDE config is at $CFG/plasma-autoscale-backup"
  step "Uninstalled. KDE keeps the scale from your last login."
}

do_install() {
  local start=1
  [[ ${1:-} == --no-start ]] && start=0

  printf '\n%s  Plasma Autoscale%s %s— per-monitor scaling for KDE Plasma (X11)%s\n\n' \
    "$bold" "$reset" "$dim" "$reset"

  step "Checking dependencies"
  local missing=()
  for dep in xrandr udevadm flock awk xrdb; do
    command -v "$dep" >/dev/null || missing+=("$dep")
  done
  command -v kwriteconfig6 >/dev/null || command -v kwriteconfig5 >/dev/null || missing+=(kwriteconfig6)
  ((${#missing[@]} == 0)) || fail "missing: ${missing[*]} (on Arch: pacman -S xorg-xrandr xorg-xrdb kconfig util-linux systemd)"
  command -v notify-send >/dev/null || warn "notify-send not found: no notifications (package libnotify)"
  [[ ${XDG_SESSION_TYPE:-x11} == x11 ]] || warn "current session is ${XDG_SESSION_TYPE}; plasma-autoscale only acts on X11"

  step "Backing up KDE config (first install only)"
  local bk="$CFG/plasma-autoscale-backup"
  if [[ ! -d $bk ]]; then
    mkdir -p "$bk"
    for f in kdeglobals kcmfonts; do [[ -f $CFG/$f ]] && cp -a "$CFG/$f" "$bk/"; done
    printf '   %s%s%s\n' "$dim" "$bk" "$reset"
  else
    printf '   %salready exists: %s%s\n' "$dim" "$bk" "$reset"
  fi

  step "Installing files"
  mkdir -p "$BIN_DIR" "$(dirname "$ENV_HOOK")" "$(dirname "$AUTOSTART")" "$STATE"
  command install -m 755 "$SRC/bin/plasma-autoscale" "$BIN"
  printf '   %s\n' "$BIN"

  cat >"$ENV_HOOK" <<HOOK
# plasma-autoscale: picks the Plasma scale from the displays present at login.
# To disable, delete this file or run: install.sh --uninstall
if [ -x "$BIN" ]; then
  eval "\$("$BIN" login 2>>"$STATE/login.log")"
fi
HOOK
  printf '   %s\n' "$ENV_HOOK"

  sed "s|@BIN@|$BIN|g; s|@STATE@|$STATE|g" "$SRC/share/plasma-autoscale.desktop.in" >"$AUTOSTART"
  printf '   %s\n' "$AUTOSTART"

  if [[ ! -f $CONF ]]; then
    command install -m 644 "$SRC/share/plasma-autoscale.conf.example" "$CONF"
    printf '   %s\n' "$CONF"
  else
    printf '   %skept: %s%s\n' "$dim" "$CONF" "$reset"
  fi

  if command -v kpackagetool6 >/dev/null; then
    step "Installing the panel widget"
    mkdir -p "$PLASMOID_ROOT"
    if [[ -d $PLASMOID_ROOT/$PLASMOID_ID ]]; then
      kpkg -u "$SRC/plasmoid" >/dev/null
    else
      kpkg -i "$SRC/plasmoid" >/dev/null
    fi
    printf '   %sPlasma Autoscale (add it to your top panel via Add Widgets…)%s\n' "$dim" "$reset"
  else
    warn "kpackagetool6 not found: skipping the panel widget (needs Plasma 6)"
  fi

  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR is not in your PATH" ;; esac

  if ((start)) && [[ ${XDG_SESSION_TYPE:-} == x11 && -n ${DISPLAY:-} ]]; then
    step "Starting the watcher in this session"
    stop_watcher
    setsid -f sh -c "exec \"$BIN\" watch >>\"$STATE/watch.log\" 2>&1" </dev/null
    "$BIN" apply 2>&1 | sed 's/^/   /' || true
  fi

  echo
  step "Done!"
  cat <<MSG
   • On your next login the native scale is picked automatically.
   • When you plug/unplug a display, compensation is applied instantly.
   • Diagnostics:  plasma-autoscale doctor
   • Current state: plasma-autoscale status
   • Settings:     $CONF
   • Panel widget: right-click the top panel → Add Widgets… → drag "Plasma Autoscale" onto it
MSG
}

case "${1:-}" in
  --uninstall|-u) do_uninstall ;;
  --help|-h) sed -n '2,7{s/^# \{0,1\}//;p}' "$0" ;;
  *) do_install "$@" ;;
esac

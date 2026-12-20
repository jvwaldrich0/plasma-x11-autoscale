#!/usr/bin/env bash
# Instalador do plasma-autoscale (escala por monitor no KDE Plasma X11).
#
#   ./install.sh              instala para o usuário atual (sem sudo)
#   ./install.sh --uninstall  remove tudo
#   ./install.sh --no-start   instala sem iniciar o watcher agora
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${PLASMA_AUTOSCALE_BIN_DIR:-$HOME/.local/bin}"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE="${XDG_CACHE_HOME:-$HOME/.cache}/plasma-autoscale"

BIN="$BIN_DIR/plasma-autoscale"
ENV_HOOK="$CFG/plasma-workspace/env/plasma-autoscale.sh"
AUTOSTART="$CFG/autostart/plasma-autoscale.desktop"
CONF="$CFG/plasma-autoscale.conf"

bold=$'\e[1m'; green=$'\e[32m'; yellow=$'\e[33m'; red=$'\e[31m'; dim=$'\e[2m'; reset=$'\e[0m'
step() { printf '%s==>%s %s\n' "$bold$green" "$reset" "$*"; }
warn() { printf '%s!!%s  %s\n' "$bold$yellow" "$reset" "$*"; }
fail() { printf '%sxx%s  %s\n' "$bold$red" "$reset" "$*" >&2; exit 1; }

stop_watcher() {
  # só o watcher deste caminho de instalação (o udevadm filho sai sozinho)
  pkill -u "$USER" -f "$BIN watch" 2>/dev/null || true
}

do_uninstall() {
  step "Parando o watcher"
  stop_watcher
  if [[ -x $BIN && ${XDG_SESSION_TYPE:-} == x11 ]]; then
    step "Removendo a compensação ativa"
    "$BIN" reset 2>/dev/null || true
  fi
  step "Removendo arquivos"
  rm -fv "$BIN" "$ENV_HOOK" "$AUTOSTART"
  rm -rf "$STATE"
  [[ -f $CONF ]] && warn "Mantive sua configuração em $CONF (apague se quiser)."
  [[ -d $CFG/plasma-autoscale-backup ]] && \
    warn "O backup das configs originais do KDE está em $CFG/plasma-autoscale-backup"
  step "Desinstalado. A escala atual do KDE continua a do último login."
}

do_install() {
  local start=1
  [[ ${1:-} == --no-start ]] && start=0

  printf '\n%s  Plasma Autoscale%s %s— escala por monitor no KDE Plasma (X11)%s\n\n' \
    "$bold" "$reset" "$dim" "$reset"

  step "Verificando dependências"
  local missing=()
  for dep in xrandr udevadm flock awk xrdb; do
    command -v "$dep" >/dev/null || missing+=("$dep")
  done
  command -v kwriteconfig6 >/dev/null || command -v kwriteconfig5 >/dev/null || missing+=(kwriteconfig6)
  ((${#missing[@]} == 0)) || fail "faltando: ${missing[*]} (no Arch: pacman -S xorg-xrandr xorg-xrdb kconfig util-linux systemd)"
  command -v notify-send >/dev/null || warn "notify-send não encontrado: sem notificações (pacote libnotify)"
  [[ ${XDG_SESSION_TYPE:-x11} == x11 ]] || warn "sessão atual é ${XDG_SESSION_TYPE}; o plasma-autoscale só atua no X11"

  step "Fazendo backup das configs do KDE (só na primeira instalação)"
  local bk="$CFG/plasma-autoscale-backup"
  if [[ ! -d $bk ]]; then
    mkdir -p "$bk"
    for f in kdeglobals kcmfonts; do [[ -f $CFG/$f ]] && cp -a "$CFG/$f" "$bk/"; done
    printf '   %s%s%s\n' "$dim" "$bk" "$reset"
  else
    printf '   %sjá existe: %s%s\n' "$dim" "$bk" "$reset"
  fi

  step "Instalando arquivos"
  mkdir -p "$BIN_DIR" "$(dirname "$ENV_HOOK")" "$(dirname "$AUTOSTART")" "$STATE"
  command install -m 755 "$SRC/bin/plasma-autoscale" "$BIN"
  printf '   %s\n' "$BIN"

  cat >"$ENV_HOOK" <<HOOK
# plasma-autoscale: escolhe a escala do Plasma conforme os monitores do login.
# Para desativar, apague este arquivo ou rode: install.sh --uninstall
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
    printf '   %smantida: %s%s\n' "$dim" "$CONF" "$reset"
  fi

  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR não está no PATH" ;; esac

  if ((start)) && [[ ${XDG_SESSION_TYPE:-} == x11 && -n ${DISPLAY:-} ]]; then
    step "Iniciando o watcher nesta sessão"
    stop_watcher
    sleep 0.5
    setsid -f sh -c "exec \"$BIN\" watch >>\"$STATE/watch.log\" 2>&1" </dev/null
    "$BIN" apply 2>&1 | sed 's/^/   /' || true
  fi

  echo
  step "Pronto!"
  cat <<MSG
   • No próximo login a escala nativa é escolhida automaticamente.
   • Ao plugar/desplugar o monitor, a compensação é aplicada na hora.
   • Diagnóstico:  plasma-autoscale doctor
   • Estado atual: plasma-autoscale status
   • Ajustes:      $CONF
MSG
}

case "${1:-}" in
  --uninstall|-u) do_uninstall ;;
  --help|-h) sed -n '2,7{s/^# \{0,1\}//;p}' "$0" ;;
  *) do_install "$@" ;;
esac

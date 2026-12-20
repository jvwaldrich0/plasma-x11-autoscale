#!/usr/bin/env bash
# Testes do plasma-autoscale com xrandr/kwriteconfig simulados.  Uso: tests/run.sh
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

check() { # descrição, arquivo, padrão (grep -E)
  if grep -qE -- "$3" "$2"; then pass=$((pass+1)); printf '  \e[32m✔\e[0m %s\n' "$1"
  else fail=$((fail+1)); printf '  \e[31m✘\e[0m %s\n     esperado /%s/ em:\n' "$1" "$3"; sed 's/^/       /' "$2"; fi
}
check_empty() {
  if [[ ! -s $2 ]]; then pass=$((pass+1)); printf '  \e[32m✔\e[0m %s\n' "$1"
  else fail=$((fail+1)); printf '  \e[31m✘\e[0m %s (esperava nada)\n' "$1"; sed 's/^/       /' "$2"; fi
}

echo "login"
setup; fixture laptop; "$BIN" login >"$T/out" 2>/dev/null
check "só notebook → escala 1.0" "$KCONF" '^kdeglobals/KScreen/ScaleFactor=1.0$'
check "só notebook → 96 DPI" "$KCONF" 'forceFontDPI=96$'
check "exporta QT_SCREEN_SCALE_FACTORS" "$T/out" "^export QT_SCREEN_SCALE_FACTORS='eDP-1-1=1.0;'"
check "Xft.dpi via xrdb" "$CALLS" 'xrdb -merge Xft.dpi: 96'
setup; fixture 4k-lid; "$BIN" login >"$T/out" 2>/dev/null
check "4K conectado → escala 1.25" "$KCONF" '^kdeglobals/KScreen/ScaleFactor=1.25$'
check "4K conectado → 120 DPI" "$KCONF" 'forceFontDPI=120$'
setup; fixture laptop; export PLASMA_AUTOSCALE_CONFIG="$T/conf"; echo 'SCALE_DEFAULT=1.1' >"$T/conf"
"$BIN" login >/dev/null 2>&1
check "respeita SCALE_DEFAULT do config" "$KCONF" 'ScaleFactor=1.1$'
setup; fixture laptop; export PLASMA_AUTOSCALE_CONFIG="$T/conf"; echo 'SCALE_DEFAULT=abc' >"$T/conf"
"$BIN" login >/dev/null 2>&1
check "config inválido cai no padrão" "$KCONF" 'ScaleFactor=1.0$'

echo "apply"
setup; fixture laptop; login_as 1.25; "$BIN" apply 2>/dev/null
check "login 4K, só notebook → scale 1.25" "$CALLS" 'xrandr --output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 0x0'
check "notifica compensação" "$CALLS" '^notify '
setup; fixture laptop; login_as 1.25; export TRANSFORMS="eDP-1-1=1.250000"; "$BIN" apply 2>/dev/null
check_empty "idempotente quando já compensado" "$CALLS"
setup; fixture 4k-lid; login_as 1.0; "$BIN" apply 2>/dev/null
check "login notebook, só 4K → scale 0.8" "$CALLS" 'xrandr --output HDMI-0 --scale 0.8000x0.8000 --filter bilinear --pos 0x0'
setup; fixture 4k-lid; login_as 1.25; export TRANSFORMS="HDMI-0=0.800000"; "$BIN" apply 2>/dev/null
check "volta ao nativo → scale 1 nearest" "$CALLS" 'xrandr --output HDMI-0 --scale 1.0000x1.0000 --filter nearest --pos 0x0'
check "sem notificação no nativo" "$CALLS" '^xrandr'
grep -q '^notify' "$CALLS" && { fail=$((fail+1)); echo "  ✘ notificou sem precisar"; }
setup; fixture side-by-side; login_as 1.25; "$BIN" apply 2>/dev/null
check "lado a lado: notebook encolhe, 4K encosta" "$CALLS" '--output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 0x0 --output HDMI-0 --scale 1.0000x1.0000 --filter nearest --pos 2400x0'
setup; fixture stacked; login_as 1.25; "$BIN" apply 2>/dev/null
check "empilhado: notebook continua embaixo do 4K" "$CALLS" '--output eDP-1-1 --scale 1.2500x1.2500 --filter bilinear --pos 1200x2160'
setup; fixture laptop; login_as 1.25; "$BIN" apply -n >"$T/out" 2>/dev/null
check "dry-run só imprime" "$T/out" '^xrandr --output eDP-1-1'
check_empty "dry-run não chama xrandr" "$CALLS"

echo "instalador"
setup; fixture laptop; export PLASMA_AUTOSCALE_BIN_DIR="$T/bin"
timeout 20 "$ROOT/install.sh" --no-start >"$T/out" 2>&1
check "termina com sucesso" "$T/out" 'Pronto!'
ls -R "$T" >"$T/tree"
check "instala o binário" "$T/tree" '^plasma-autoscale$'
check "instala o hook de login" "$T/tree" '^plasma-autoscale\.sh$'
check "instala o autostart" "$T/tree" '^plasma-autoscale\.desktop$'
check "autostart aponta para o binário" "$T/cfg/autostart/plasma-autoscale.desktop" "^Exec=.*$T/bin/plasma-autoscale\" watch"
XDG_SESSION_TYPE=none timeout 20 "$ROOT/install.sh" --uninstall >"$T/out" 2>&1
ls -R "$T" >"$T/tree"
if grep -qE '^plasma-autoscale(\.sh|\.desktop)?$' "$T/tree"; then fail=$((fail+1)); echo "  ✘ desinstalação deixou arquivos"
else pass=$((pass+1)); printf '  \e[32m✔\e[0m desinstala tudo\n'; fi
unset PLASMA_AUTOSCALE_BIN_DIR

echo
printf '%d passaram, %d falharam\n' "$pass" "$fail"
((fail == 0))

#!/bin/bash
# Unified Linux entry point for StageView (.deb, portable bundle, /usr/bin)
set -u
root=$(dirname -- "$(readlink -f -- "$0")")
app="$root/stageview.bin"
mode=default
if grep -Eiq '^ID="?(uos|uniontech)"?$' /etc/os-release 2>/dev/null &&
   grep -Eq '^VERSION_ID="?20([.][0-9]+)?"?$' /etc/os-release 2>/dev/null &&
   [[ -z ${FLUTTER_LINUX_RENDERER:-} ]]; then
  mode=software
fi
for arg in "$@"; do
  if [[ $arg == --safe-mode ]]; then mode=safe; fi
done

run_app() {
  if [[ $mode != default ]]; then
    export STAGEVIEW_IMPELLER=0 FLUTTER_LINUX_RENDERER=software
  fi
  if [[ $mode == safe || $mode == mesa ]]; then
    export STAGEVIEW_SAFE_MODE=1
    if [[ -n ${DISPLAY:-} ]]; then export GDK_BACKEND=x11; fi
    if [[ $mode == mesa ]]; then
      export FLUTTER_LINUX_RENDERER=opengl LIBGL_ALWAYS_SOFTWARE=1
    fi
  fi
  echo "stageview: mode=$mode" >&2
  exec "$app" "$@"
}

report() (
  umask 077
  dir="${XDG_STATE_HOME:-$HOME/.local/state}/stageview"
  mkdir -p -- "$dir" || return
  file=$(mktemp "$dir/.startup.XXXXXXXX") || return
  {
    printf '%s mode=%s exit=%d elapsed=%ds arch=%s\n' "$(date -Is)" "$mode" "$rc" "$elapsed" "$(uname -m)"
    grep -E '^(ID|VERSION_ID)=' /etc/os-release 2>/dev/null || true
    LC_ALL=C ldd "$app" 2>&1 | grep 'not found' || true
  } > "$file"
  mv -f -- "$file" "$dir/startup.log"
)

while :; do
  start=$SECONDS
  run_app "$@" &
  child=$!
  trap 'kill -TERM "$child" 2>/dev/null; exit 143' TERM INT HUP
  wait "$child"
  rc=$?
  trap - TERM INT HUP
  elapsed=$((SECONDS - start))
  case $rc in 0|129|130|137|143) exit "$rc";; esac
  report
  if (( elapsed >= 20 )); then exit "$rc"; fi
  if [[ $mode == default || $mode == software ]]; then
    mode=safe
  elif [[ $mode == safe ]]; then
    mode=mesa
  else
    message="StageView 启动失败（退出码 $rc）。请查看 ${XDG_STATE_HOME:-$HOME/.local/state}/stageview/startup.log"
    echo "$message" >&2
    if command -v notify-send >/dev/null; then notify-send -u critical 'StageView' "$message"; fi
    exit "$rc"
  fi
done

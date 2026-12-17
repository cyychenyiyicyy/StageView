#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
cd /packages
sha256sum -c *.deb.sha256
if grep -q 'VERSION_CODENAME=buster' /etc/os-release; then
  sed -i 's|deb.debian.org/debian|archive.debian.org/debian|g; s|security.debian.org|archive.debian.org|g; /buster-updates/d' /etc/apt/sources.list
fi
apt-get update -qq
apt-get install -y --no-install-recommends ./*.deb
dpkg-query -W stageview libegl1 libgles2 libgl1 libegl-mesa0

find /opt/stageview -type f \( -name stageview.bin -o -name '*.so*' \) -print0 |
  while IFS= read -r -d '' file; do
    echo "$file"
    if ! ldd "$file" > /tmp/libs 2>&1; then
      cat /tmp/libs
      if [[ "$file" != */libapp.so ]] || ! grep -Eq 'statically linked|not a dynamic executable' /tmp/libs; then exit 1; fi
    fi
    if grep 'not found' /tmp/libs; then exit 1; fi
  done
echo 'PASS all ELF dependencies resolved'

apt-get install -y --no-install-recommends xvfb xauth x11-utils dbus-x11
useradd -m viewer
cd /home/viewer
for mode in default software safe; do
  extra=()
  screen="-screen 0 1440x900x24"
  if [[ $mode != default ]]; then screen+=" -extension GLX"; fi
  flags=()
  if [[ $mode == software ]]; then
    extra+=("FLUTTER_LINUX_RENDERER=software")
  elif [[ $mode == safe ]]; then
    flags+=(--safe-mode)
  fi
  runuser -u viewer -- env LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11 "${extra[@]}" \
    xvfb-run -a -s "$screen" dbus-run-session -- bash -eu -s -- "$mode" "${flags[@]}" <<'CHECK'
mode=$1
shift
stageview "$@" > /tmp/sv.log 2>&1 &
app=$!
trap 'cat /tmp/sv.log; kill "$app" 2>/dev/null || true' EXIT
for i in $(seq 1 50); do
  kill -0 "$app"
  xwininfo -root -tree > /tmp/windows
  win=$(awk '/[Ss]tage[Vv]iew/ && /[0-9][0-9][0-9]+x[0-9][0-9][0-9]+/ {print $1; exit}' /tmp/windows)
  if [[ -n $win ]] && grep -q 'stageview: first frame' /tmp/sv.log && xwininfo -id "$win" | grep -q 'Map State: IsViewable'; then
    grep "$win " /tmp/windows
    sleep 3
    kill -0 "$app"
    xwininfo -id "$win" | grep 'Map State: IsViewable'
    echo "PASS $mode first frame and visible desktop window stayed open"
    exit 0
  fi
  sleep .5
done
cat /tmp/windows
exit 1
CHECK
done

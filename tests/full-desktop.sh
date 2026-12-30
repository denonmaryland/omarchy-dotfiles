#!/usr/bin/env bash
# Install these dots into a brand-new Omarchy home and start the real desktop
# with them, on whatever Omarchy version this machine runs. Run it after each
# Omarchy update.
#
# Everything happens in a bubblewrap sandbox: throwaway home, its own processes
# and sockets, no network, and the system mounted read-only. A nested Hyprland
# window appears on this desktop while it runs. Your config is not touched.
#
# Usage:
#   tests/full-desktop.sh              # logs and screenshots in a new /tmp folder
#   tests/full-desktop.sh --out DIR    # choose where they go
#
# Requires an Omarchy desktop plus bwrap, git, grim, ImageMagick, jq and python3.
set -uo pipefail

ids=(hello-lock omarchy-theme-studio omarchy-tricky-tiles omarchy-softly)

# ---------------------------------------------------------------- outside ---
if [[ ${1:-} != "--inside" ]]; then
  repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  out=""
  while (( $# )); do
    case "$1" in
      --out) out="${2:?--out needs a directory}"; shift 2 ;;
      -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
      *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
  done
  for tool in bwrap dbus-run-session git grim jq magick python3 Hyprland hyprctl quickshell; do
    command -v "$tool" >/dev/null || { echo "FAIL: $tool not found" >&2; exit 1; }
  done
  parent="${WAYLAND_DISPLAY:?Run this from a Wayland session}"
  [[ "$parent" == /* ]] || parent="$XDG_RUNTIME_DIR/$parent"
  out="${out:-$(mktemp -d "${TMPDIR:-/tmp}/omarchy-dotfiles-desktop-XXXXXX")}"
  mkdir -p "$out/repos"
  out="$(cd "$out" && pwd)"

  # The sandbox has no network, so fetch the plugins with their own repos first.
  for id in "${ids[@]}"; do
    [[ -d "$out/repos/$id" ]] ||
      git clone -q --bare "https://github.com/denonmaryland/$id" "$out/repos/$id" ||
      { echo "FAIL: could not download $id" >&2; exit 1; }
  done

  run=/run/user/$UID
  # `omarchy restart shell` waits a minute for a systemd service the sandbox
  # doesn't have. The test restarts the shell itself.
  restart="$(realpath "$(command -v omarchy-restart-shell)")"
  # The dots must not need qt6-5compat: Omarchy doesn't ship it, and removing an
  # app can take it away. Hide it so using it again fails here.
  hide=()
  compat=/usr/lib/qt6/qml/Qt5Compat
  [[ -d "$compat" ]] && hide=(--tmpfs "$compat")
  timeout --kill-after=5 170 bwrap \
    --ro-bind / / --dev /dev --dev-bind-try /dev/dri /dev/dri --proc /proc \
    --tmpfs /tmp --tmpfs /home --tmpfs /root --tmpfs /run \
    --perms 0700 --dir "$run" --ro-bind "$parent" "$run/parent-wayland" \
    --dir /home/tester --ro-bind "$repo" /tmp/dots --bind "$out" /tmp/out \
    --ro-bind /usr/bin/true "$restart" "${hide[@]}" \
    --unshare-pid --unshare-net --unshare-ipc --die-with-parent --new-session \
    --clearenv --setenv HOME /home/tester --setenv USER "$(id -un)" \
    --setenv PATH /usr/local/bin:/usr/bin --setenv LANG "${LANG:-C.UTF-8}" \
    --setenv XDG_RUNTIME_DIR "$run" --setenv OMARCHY_PATH /usr/share/omarchy \
    --setenv XDG_CURRENT_DESKTOP Hyprland --setenv XDG_SESSION_TYPE wayland \
    --chdir /home/tester \
    dbus-run-session -- bash /tmp/dots/tests/full-desktop.sh --inside 3>&1 > "$out/session.log" 2>&1
  status=$?
  echo "Logs and screenshots: $out"
  exit "$status"
fi

# ----------------------------------------------------------------- inside ---
exec >&3   # results only; services started over D-Bus log to session.log
out=/tmp/out
passed=0 failed=0
ok() { echo "  ok   $1"; passed=$((passed + 1)); }
bad() { echo "  FAIL $1"; failed=$((failed + 1)); }
finish() {
  echo
  echo "$passed passed, $failed failed (Omarchy $(pacman -Q omarchy 2>/dev/null | cut -d' ' -f2))"
  exit $(( failed > 0 ))
}

cp -rT /etc/skel "$HOME"
theme="$(ls /usr/share/omarchy/themes | grep -x tokyo-night || ls /usr/share/omarchy/themes | head -1)"
git config --global url."file://$out/repos/".insteadOf https://github.com/denonmaryland/
git config --global safe.directory '*'
omarchy-theme-set "$theme" > "$out/theme.log" 2>&1 || true

start_shell() {
  quickshell -n -p "$OMARCHY_PATH/shell" > "$out/$1" 2>&1 &
  shell_pid=$!
  for _ in $(seq 1 150); do
    omarchy-shell shell ping >/dev/null 2>&1 && return 0
    sleep 0.1
  done
  return 1
}
has_layer() { hyprctl layers -j | grep -q "\"$1\""; }

echo "stock Omarchy"
# Omarchy starts its shell through systemd, which the sandbox doesn't have, so
# the shell is started directly here and again after the install.
WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/parent-wayland" Hyprland -c "$HOME/.config/hypr/hyprland.lua" \
  > "$out/hyprland.log" 2>&1 &
for _ in $(seq 1 100); do
  HYPRLAND_INSTANCE_SIGNATURE="$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)"
  export HYPRLAND_INSTANCE_SIGNATURE
  [[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ]] && hyprctl monitors -j 2>/dev/null | jq -e 'length > 0' >/dev/null 2>&1 && break
  sleep 0.1
done
WAYLAND_DISPLAY="$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'wayland-*' ! -name '*.lock' -printf '%f\n' | head -1)"
export WAYLAND_DISPLAY
[[ -n "$WAYLAND_DISPLAY" ]] || { bad "Hyprland did not start (hyprland.log)"; finish; }
# A virtual screen can be captured even while the test window is out of sight.
hyprctl output create headless SHOT >/dev/null
only_shot() {
  hyprctl monitors -j | jq -r '.[].name | select(. != "SHOT")' | while read -r name; do
    hyprctl eval "hl.monitor({ output = \"$name\", disabled = true })" >/dev/null
  done
}
only_shot
start_shell stock-shell.log && ok "the stock desktop starts" || { bad "the stock desktop did not start"; finish; }

echo "installer"
if bash /tmp/dots/install.sh --yes > "$out/install.log" 2>&1; then ok "install.sh finishes"
else bad "install.sh stopped (install.log)"; finish; fi
if grep -q 'Not installed' "$out/install.log"; then bad "$(grep 'Not installed' "$out/install.log")"
else ok "Hello Lock, Theme Studio, Tricky Tiles and Softly are installed"; fi

echo "Pebble desktop"
hyprctl reload >/dev/null; sleep 1; only_shot; sleep 0.5
errors="$(hyprctl configerrors | sed '/^\s*$/d')"
[[ -z "$errors" || "$errors" == "no errors" ]] && ok "no Hyprland config errors" || { bad "Hyprland config errors:"; echo "$errors"; }

kill "$shell_pid"; wait "$shell_pid" 2>/dev/null
# Hello Lock greets a fresh install with its setup, which would cover the panels.
# Skip it here; it is opened at the end instead.
"$HOME/.config/omarchy/plugins/hello-lock/bin/hello-config" done >/dev/null 2>&1
start_shell shell.log && ok "the shell starts" || bad "the shell did not start"
# The first start compiles every plugin, so give it time: the rail has to be on
# screen and its last widgets have to answer.
for _ in $(seq 1 90); do
  has_layer denon-shell && quickshell ipc -p "$OMARCHY_PATH/shell" show 2>/dev/null | grep -q '^target denon.corner$' && break
  sleep 0.5
done
has_layer denon-shell && ok "the Pebble rail is up" || bad "the Pebble rail is missing"
sleep 3
shot() { timeout 3 grim -o SHOT "$out/$1.png" 2>/dev/null || echo "  (no screenshot of $1)"; }
shot desktop

# Every plugin the layout turns on has to be known to the shell and enabled.
omarchy-shell shell listPlugins > "$out/plugins.json" 2>/dev/null
# denon.menu is a menu the shell loads on demand; it reports "enabled" only when
# it is also placed in the bar. The panel check below opens it.
missing="$(jq -r '[.plugins[].id, .bar.id, (.bar.layout[][].id)] | unique[]' "$HOME/.config/omarchy/shell.json" | grep -vx denon.menu |
  while read -r id; do jq -e --arg id "$id" 'any(.[]; .id == $id and .enabled)' "$out/plugins.json" >/dev/null || echo "$id"; done)"
[[ -z "$missing" ]] && ok "every plugin in the layout is loaded" || bad "not loaded: $(paste -sd' ' <<<"$missing")"

echo "panels"
panel() {
  local name="$1" shut="$2"; shift 2
  if ! omarchy-shell "$@" >/dev/null 2>"$out/panel.err"; then bad "$name: $(head -1 "$out/panel.err")"; return; fi
  local changed=0
  # It has to be on screen: at least 1% of the pixels differ from the desktop.
  for _ in 1 2 3 4 5 6; do
    sleep 0.6; shot "panel-$name"
    changed="$(magick "$out/desktop.png" "$out/panel-$name.png" -compose difference -composite \
      -colorspace gray -threshold 3% -format '%[fx:mean*100]' info: 2>/dev/null)"
    awk -v c="${changed:-0}" 'BEGIN { exit !(c >= 1) }' && break
  done
  kill -0 "$shell_pid" 2>/dev/null || { bad "$name crashed the shell"; finish; }
  awk -v c="${changed:-0}" 'BEGIN { exit !(c >= 1) }' && ok "$name" || bad "$name did not appear (${changed:-0}% of the screen changed)"
  # shellcheck disable=SC2086
  omarchy-shell $shut >/dev/null 2>&1; sleep 0.5
}
for name in audio network bluetooth monitor clock weather agents; do
  panel "$name" "omarchy.$name close" "omarchy.$name" open
done
for name in corner studio settings about; do panel "$name" "denon.$name close" "denon.$name" open; done
# Not checked: the power drawer. Like Omarchy's own, it hides without a battery,
# and the sandbox has none.
panel menu "shell hideAll" shell toggle omarchy.menu
panel lock-preview "lock hidePreview" lock preview
panel app-grid "denon.apps close" denon.apps grid

# The grid hides what Omarchy's own launcher hides.
want="$( { bash "$OMARCHY_PATH/shell/services/desktop-entries.sh" "$XDG_CURRENT_DESKTOP" | sed -n 's/^hidden\t//p'
           sed '/^\s*#/d; /^\s*$/d; s/\.desktop$//' "$OMARCHY_PATH/default/omarchy/launcher.hides"; } | sort -u | wc -l)"
got="$(omarchy-shell denon.apps state | jq -r .hidden)"
[[ "$got" == "$want" ]] && ok "the app grid hides the same $want apps as Omarchy" || bad "the app grid hides $got apps, Omarchy hides $want"

panel hello-lock-setup "shell ping" lock onboarding

kill -0 "$shell_pid" 2>/dev/null && ok "the shell is still running" || bad "the shell crashed"
sed 's/\x1b\[[0-9;]*m//g' "$out/shell.log" |
  grep -E 'falling back|is not a type|failed to load|TypeError|ReferenceError|Cannot assign|non-existent property|No such file' |
  sort | uniq -c > "$out/shell-errors.txt"
[[ -s "$out/shell-errors.txt" ]] && { bad "shell errors:"; cut -c1-240 "$out/shell-errors.txt"; } || ok "no shell errors"
finish

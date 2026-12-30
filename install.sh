#!/usr/bin/env bash
# Install these dots on top of a working Omarchy install.
# Everything it replaces is copied to ~/.config/omarchy-dotfiles-backup/<time>-<id>/ first.
#
#   ./install.sh          install, asking once before changing anything
#   ./install.sh --yes    install without asking
#   ./install.sh --gtk    also style native GTK apps
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config="$HOME/.config"

auto=0
gtk=0
for option in "$@"; do
  case "$option" in
    --yes) auto=1 ;;
    --gtk) gtk=1 ;;
    *) echo "usage: ./install.sh [--yes] [--gtk]" >&2; exit 2 ;;
  esac
done

if ! command -v omarchy >/dev/null 2>&1; then
  echo "omarchy not found. These dots need Omarchy (https://omarchy.org)." >&2
  exit 1
fi

# Omarchy and these plugins read ~/.config directly, so a different
# XDG_CONFIG_HOME would split the install across two places.
if [[ -n "${XDG_CONFIG_HOME:-}" && "$(realpath -m "$XDG_CONFIG_HOME")" != "$(realpath -m "$config")" ]]; then
  echo "XDG_CONFIG_HOME is set to $XDG_CONFIG_HOME. These dots only support ~/.config." >&2
  exit 1
fi

# Plugins installed from their own repos: "<git url> <plugin id>".
external=(
  "https://github.com/denonmaryland/hello-lock hello-lock"
  "https://github.com/denonmaryland/omarchy-theme-studio io.github.denonmaryland.theme-studio"
  "https://github.com/denonmaryland/omarchy-tricky-tiles io.github.denonmaryland.tricky-tiles"
  "https://github.com/denonmaryland/omarchy-softly io.github.denonmaryland.softly"
)

if (( !auto )); then
  cat <<EOF
This will install into your home folder:
  - 31 shell plugins       -> ~/.config/omarchy/plugins/
  - bar layout             -> ~/.config/omarchy/shell.json
  - Hyprland look and keys -> ~/.config/hypr/ (monitors.lua is left alone)
  - fastfetch and foot     -> ~/.config/fastfetch/, ~/.config/foot/
  - helper scripts         -> ~/.local/share/, ~/.local/bin/
  - Hello Lock, Theme Studio, Tricky Tiles and Softly from their own GitHub repos

Anything it replaces is backed up to a new folder in ~/.config/omarchy-dotfiles-backup/.
EOF
  if (( gtk )); then
    echo "Also add Pebble imports to GTK 3 and 4 and a theme-set hook."
  fi
  read -r -p "Continue? [y/N] " answer || answer=""
  [[ "$answer" == [yY]* ]] || { echo "Nothing changed."; exit 0; }
fi

# A fresh, unique backup folder for this run.
mkdir -p "$config/omarchy-dotfiles-backup"
backup="$(mktemp -d "$config/omarchy-dotfiles-backup/$(date +%Y%m%d-%H%M%S)-XXXX")"

# Mark this as an install with per-path tracking, even if interrupted early.
: > "$backup/.targets"

# Save a copy of a path (if it exists) into the backup, keeping its place
# relative to $HOME. Only the first copy of each path is kept.
save() {
  local dest="$1" rel="${1#"$HOME"/}"
  [[ ( -e "$dest" || -L "$dest" ) && ! -e "$backup/$rel" && ! -L "$backup/$rel" ]] || return 0
  mkdir -p "$backup/$(dirname "$rel")"
  cp -a "$dest" "$backup/$rel"
}

# Replace a file or folder with ours, after saving the original.
place() {
  local src="$1" dest="$2"
  save "$dest"
  # A first installation may predate a new plugin or helper. Record exactly
  # which targets this run touched, including those that had no original.
  printf '%s\n' "${dest#"$HOME"/}" >> "$backup/.targets"
  rm -rf -- "$dest"
  mkdir -p "$(dirname "$dest")"
  cp -a "$src" "$dest"
}

# The original bar layout, before `omarchy plugin add --enable` changes it.
save "$config/omarchy/shell.json"

echo "Installing plugins..."
for plugin in "$here"/plugins/*/; do
  place "${plugin%/}" "$config/omarchy/plugins/$(basename "$plugin")"
done

echo "Installing helpers..."
for dir in "$here"/local/share/*/; do
  place "${dir%/}" "$HOME/.local/share/$(basename "$dir")"
done
for bin in "$here"/local/bin/*; do
  place "$bin" "$HOME/.local/bin/$(basename "$bin")"
  chmod +x "$HOME/.local/bin/$(basename "$bin")"
done

echo "Installing Hyprland, fastfetch and foot config..."
for file in "$here"/hypr/*.lua; do
  place "$file" "$config/hypr/$(basename "$file")"
done
place "$here/fastfetch/config.jsonc" "$config/fastfetch/config.jsonc"
place "$here/fastfetch/dashboard.py" "$config/fastfetch/dashboard.py"
place "$here/foot/foot.ini" "$config/foot/foot.ini"

# Touchpad drawer: write its settings file once, from the current values.
if [[ ! -e "$config/hypr/touchpad-control.lua" ]] &&
   hyprctl devices -j 2>/dev/null | grep -qi '"name": *"[^"]*touchpad'; then
  python3 "$HOME/.local/share/touchpad-control/control.py" init >/dev/null 2>&1 ||
    echo "  touchpad controls not set up (you can still use the defaults)"
fi

echo "Adding Hello Lock, Theme Studio, Tricky Tiles and Softly..."
missing=()
for entry in "${external[@]}"; do
  read -r repo id <<<"$entry"
  save "$config/omarchy/plugins/$id"
  if [[ -f "$config/omarchy/plugins/$id/manifest.json" ]]; then
    # Already installed (a re-run): update it in place and make sure it's on.
    omarchy plugin update "$id" --yes || echo "  could not update $id; keeping the installed copy"
    omarchy plugin enable "$id" >/dev/null 2>&1 || true
    continue
  fi
  if ! omarchy plugin add "$repo" --enable --yes || [[ ! -f "$config/omarchy/plugins/$id/manifest.json" ]]; then
    echo "  could not add $repo (try later: omarchy plugin add $repo --enable)"
    missing+=("$id")
  fi
done

# The bar layout goes last: it names the plugins above. Anything that failed
# to install is left out, and the stock lock screen stays on without Hello Lock.
place "$here/omarchy/shell.json" "$config/omarchy/shell.json"
# Pebble doesn't style the dock, so keep the user's own dock settings. Omarchy
# 4.6 saves there when the dock shows (its update hides it until the pointer
# reaches the edge); without them 4.6 shows the dock on every empty workspace.
old_shell="$backup/${config#"$HOME"/}/omarchy/shell.json"
if [[ -f "$old_shell" ]]; then
  python3 - "$config/omarchy/shell.json" "$old_shell" <<'PY' || echo "Couldn't keep your dock settings; set them again from the dock's right-click menu." >&2
import json, sys
path, old_path = sys.argv[1], sys.argv[2]
try:
    old = json.load(open(old_path))
except (OSError, ValueError):
    sys.exit(0)
if isinstance(old, dict) and isinstance(old.get("dock"), dict):
    d = json.load(open(path))
    d["dock"] = old["dock"]
    with open(path, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")
PY
fi
if (( ${#missing[@]} )); then
  python3 - "$config/omarchy/shell.json" "${missing[@]}" <<'PY'
import json, sys
path, missing = sys.argv[1], set(sys.argv[2:])
d = json.load(open(path))
d["plugins"] = [p for p in d.get("plugins", []) if p.get("id") not in missing]
for side, items in d.get("bar", {}).get("layout", {}).items():
    d["bar"]["layout"][side] = [w for w in items if w.get("id") not in missing]
if "hello-lock" in missing:
    d["disabledPlugins"] = [p for p in d.get("disabledPlugins", []) if p != "omarchy.lock"]
json.dump(d, open(path, "w"), indent=2)
PY
fi

if (( gtk )); then
  for version in 3 4; do
    save "$config/gtk-$version.0/gtk.css"
    save "$config/gtk-$version.0/omarchy-pebble.css"
  done
  save "$config/omarchy/hooks/theme-set.d/90-pebble-gtk"
  if /usr/bin/python3 -B "$HOME/.local/share/omarchy-shape/pebble_gtk.py" --enable; then
    echo "Pebble GTK enabled. Reopen GTK apps to load it."
  else
    echo "Desktop installed without changing the GTK theme." >&2
  fi
fi

echo "Reloading..."
hyprctl reload >/dev/null 2>&1 || true
omarchy restart shell >/dev/null 2>&1 || true

cat <<EOF

Done. Backups of anything replaced are in:
  $backup
EOF
if (( ${#missing[@]} )); then
  echo "Not installed (left out of the bar): ${missing[*]}"
fi
echo 'To put your own name on the menu and fastfetch, see "Make it yours" in the README.'

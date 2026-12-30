<div align="center">

<img src="docs/wordmark.svg" alt="My Omarchy Dotfiles" width="700">

<p><strong>My whole Omarchy desktop, ready to install.</strong><br>
Pebble Shell brings the rail, menu, drawers and Settings together in your Omarchy theme.</p>

<p>
<a href="https://omarchy.org"><img alt="Omarchy 4.0.6+, 4.5 and 4.6" src="https://img.shields.io/badge/omarchy-4.0.6%2B%20%7C%204.5%20%7C%204.6-7AA2F7?style=flat-square"></a>
<img alt="Hyprland 0.56+" src="https://img.shields.io/badge/hyprland-0.56%2B-1E2330?style=flat-square">
<img alt="31 plugins" src="https://img.shields.io/badge/shell%20plugins-31-1E2330?style=flat-square">
<img alt="Backs up first" src="https://img.shields.io/badge/installer-backs%20up%20first-1E2330?style=flat-square">
<a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-1E2330?style=flat-square"></a>
</p>

<img src="docs/fastfetch-claude.webp" alt="fastfetch dashboard next to Claude Code, Artzen theme" width="880">

</div>

<br>

<table align="center">
<tr>
<td align="center" width="33%"><h3>One surface</h3>The rail and frame share one frosted surface. Move the rail to any edge from Settings.</td>
<td align="center" width="33%"><h3>Everything close</h3>A quarter-circle corner for brightness, volume, mic and toggles, a search-first menu on Super + Space, and drawers for Wi-Fi, sound, power and more.</td>
<td align="center" width="33%"><h3>Tuned look</h3>Shape links the corners of your windows, panels and controls. Adjust blur and depth in Studio or pick a new theme in Settings.</td>
</tr>
</table>

<br>

<table>
<tr>
<td width="50%"><img src="docs/fastfetch-corner.webp" alt="fastfetch dashboard and the control corner, Artzen theme"></td>
<td width="50%"><img src="docs/usage-limits.webp" alt="Claude Code and Codex usage limits drawer, Artzen theme"></td>
</tr>
<tr>
<td width="50%"><img src="docs/theme-studio.webp" alt="Theme Studio over the Arc Blueberry theme"></td>
<td width="50%"><img src="docs/menu-calendar.webp" alt="Calendar and the search-first menu, Arc Blueberry theme"></td>
</tr>
</table>

<p align="center"><sub>
Themes: Artzen and Arc Blueberry. The screenshots show my own name ("MARY") as the menu and fastfetch title;
a fresh install says OMARCHY until you <a href="#make-it-yours">set yours</a>.
The usage drawer's banked-reset button ships for Codex only.
</sub></p>

Most of it was made by describing what I wanted to Claude Code, having it show me ten or more takes, then iterating on the one I liked.

## Pebble Settings

Open **Studio → Settings** or press **Super + Space**, then **Ctrl + ,** for Quick controls. The sound and brightness sliders use the same controls as the rail. Follow a link to a drawer and use its back arrow or **Alt + Left** to return.

<p align="center"><img src="docs/quick-controls.png" alt="Pebble Settings showing sound, brightness, network, Bluetooth and power controls" width="820"><br><sub>Quick controls with sample readings</sub></p>

| To change | Where to go |
|---|---|
| Theme, wallpaper or font | Settings → Appearance |
| Window depth, transparency or corners | Settings → Windows → Depth, Material or Shape |
| Rail position and layout | Settings → Rail |
| Animations and touchpad gestures | Settings → Motion with Tricky Tiles installed |
| Brightness, night light and display information | Settings → Display |
| A command, app or open window | **Ctrl + K** inside the menu |

Already using Pebble? [Update your existing install](#update-pebble).

## What you get

<table>
<tr>
<td width="50%" valign="top"><strong>Pebble Shell.</strong><br>The bar starts as a rail down the left edge that joins the screen frame, blurred as one surface so there's no seam. Workspaces, clock, weather and tray live in it.</td>
<td width="50%" valign="top"><strong>Control corner.</strong><br>A quarter-circle drawer out of the rail's bottom corner: brightness, volume and mic as arcs, quick toggles, battery and power profile.</td>
</tr>
<tr>
<td width="50%" valign="top"><strong>Search-first menu.</strong><br>Super + Space opens "What do you need?": type to search every Omarchy action, or browse Apps, Style, Setup and the rest. It carries your own name as its title.</td>
<td width="50%" valign="top"><strong>Studio drawer.</strong><br>Glass (opacity, blur, backdrop), Depth (recessed or raised windows, tuned for light and dark themes), Tricky Tiles motion and display in one place.</td>
</tr>
<tr>
<td width="50%" valign="top"><strong>fastfetch dashboard.</strong><br>Hardware, live telemetry, system, desktop and network cards with your logo, laid out to fit the terminal's width.</td>
<td width="50%" valign="top"><strong>Usage limits.</strong><br>Claude Code and Codex weekly limits and today's tokens in the bar, read from your own signed-in CLIs.</td>
</tr>
</table>

## Everything in it

**Shell and bar**

| Plugin | What it does |
|---|---|
| `denon.shell` | The rail and screen frame share a frosted surface. This is the bar. |
| `denon.bar` | Shared drawer and motion code the other panels use (also works as a floating pill bar on its own). |
| `denon.corner` | Quarter-circle drawer out of the rail's bottom corner: brightness, volume, mic, toggles, battery. |
| `denon.menu` | Search-first desktop menu (Super + Space). |
| `denon.studio` | Glass, Depth, rail controls and a shortcut to Settings. |
| `denon.settings` | Nine searchable pages for appearance, machine controls and system information. |
| `denon.glass` | Opacity, blur and backdrop controls. |
| `denon.recess` | Depth: recessed or raised windows, tuned separately for light and dark themes. |
| `denon.workspaces`, `denon.clock`, `denon.weather`, `denon.tray`, `denon.indicators` | Restyled bar widgets. |

**Panels and system UI**

| Plugin | What it does |
|---|---|
| `denon.audio`, `denon.network`, `denon.bluetooth`, `denon.power`, `denon.monitor`, `denon.touchpad` | Drawers for sound, Wi-Fi, Bluetooth, power, display and touchpad. |
| `denon.notifications`, `denon.osd`, `denon.polkit`, `denon.battery` | Notifications, on-screen display, password prompt and low-battery warning, restyled to match. |
| `denon.agents` | Claude Code and Codex usage limits in the bar. Uses your own signed-in CLIs. |
| `denon.about`, `denon.apps` | Machine details and an app grid. Run `omarchy-shell denon.apps grid` to open the grid. |
| `denon.clipboard`, `denon.emojis`, `denon.image-picker`, `denon.reminders` | Clipboard history, emoji, wallpaper and reminder pickers. |
| `denon.dropbox` | Optional sync status. Left off the default rail. |

**Installed from their own repos** by `install.sh`:

- [Hello Lock](https://github.com/denonmaryland/hello-lock): the lock screen.
- [Theme Studio](https://github.com/denonmaryland/omarchy-theme-studio): the theme and wallpaper picker.
- [Tricky Tiles](https://github.com/denonmaryland/omarchy-tricky-tiles): smoother window and workspace motion with trackpad swipes.
- [Softly](https://github.com/denonmaryland/omarchy-softly): tap a key, speak, tap again. Local Whisper dictation through [Voxtype](https://voxtype.io).

**Config**

- `hypr/`: scrolling (carousel) layout, rounded corners, macOS-style animations, blur rules for the shell, keybindings, natural scrolling, four-finger Brave tab swipes.
- `fastfetch/`: the dashboard-style fastfetch.
- `foot/`: terminal config.

## Themes

The desktop screenshots use these themes and their included wallpapers.

- **Artzen** by tahfizhabib: `omarchy theme install https://github.com/tahfizhabib/omarchy-artzen-theme`
- **Arc Blueberry** by vale-c: `omarchy theme install https://github.com/vale-c/omarchy-arc-blueberry`

## Install

You need a working Omarchy 4 install (4.0.6 or newer; 4.5 and 4.6 supported). The installer adds no system packages.

```bash
git clone https://github.com/denonmaryland/omarchy-dotfiles
cd omarchy-dotfiles
./install.sh
```

The script lists what it will change and asks once. Everything it replaces is copied to `~/.config/omarchy-dotfiles-backup/<time>/` first. It never touches `hypr/monitors.lua`.

The installer reloads Hyprland and restarts the shell. If a previous session is still showing the old UI, log out and back in.

## Update Pebble

From the folder where you cloned this repo, on the `main` branch, run the following commands.

```bash
git pull --ff-only
./install.sh
```

Review your local changes first. The installer replaces the bundled plugins, shell layout and listed configs. Compare custom keybindings and bar edits with the backup it prints afterwards. Your monitor file and existing dock settings are preserved. The four external plugins update separately during the install.

### Optional GTK styling

Use `./install.sh --gtk` on a fresh install or update to apply Pebble colors, selected rows and Shape corners to GTK 3 and GTK 4 apps. Regular installs leave GTK alone. To opt in after installing, without reinstalling the desktop, use the standalone helper.

```bash
python3 ~/.local/share/omarchy-shape/pebble_gtk.py --enable
```

Pebble adds an import before your existing `gtk.css` rules, writes `omarchy-pebble.css` and refreshes it with a theme hook and on Shape saves. Use `--disable` in place of `--enable` to remove the import, generated styles and hook. Reopen running apps to see changes. Some sandboxed and custom-drawn apps ignore these rules.

### Installing with an AI agent

Paste this repository's link into your coding agent (Claude Code, Codex and so on) and ask it to install the dots. For the agent:

1. Confirm this is an Omarchy 4 system: `omarchy plugin list` should run. Stop if it doesn't.
2. Clone the repo and run the installer without the prompt:

   ```bash
   git clone https://github.com/denonmaryland/omarchy-dotfiles ~/omarchy-dotfiles
   ~/omarchy-dotfiles/install.sh --yes
   ```

3. Check that `omarchy plugin list --json` shows `denon.shell` and `hello-lock` enabled, and pass on any "could not add" lines the installer printed.
4. Tell the user where the backup folder is (the installer prints it) and how to set their name (see "Make it yours").

Don't copy files into `~/.config` by hand or edit `hypr/monitors.lua`. The installer backs up everything it replaces; hand edits skip that.

### The rail turned into the plain Omarchy bar

Older versions needed the system package `qt6-5compat`. Removing
an app that had brought it in (Kdenlive, for example) could remove it too, and
after the next reboot the rail and Workspaces were gone. Pebble no
longer needs that package: pull this repo and re-run `./install.sh`.

### Updating to Omarchy 4.6

Already have Pebble and updating Omarchy to 4.6? Pull this repo and re-run
`./install.sh` (it backs up first), then log out and back in. What changes:

- **The rail keeps working.** 4.6 removed a helper the rail used to redraw
  itself after a monitor moves; Pebble now carries its own copy, which turns
  itself off on Hyprland 0.57 (4.6), where it's no longer needed.
- **Your swipes stay Pebble's.** 4.6 adds default three- and four-finger
  swipes, which would block Tricky Tiles' three-finger swipes and the Brave
  four-finger tab swipes. Pebble turns Omarchy's off in `hypr/hyprland.lua`
  (`omarchy_default_gestures = false`). Delete that line to use Omarchy's
  swipes instead.
- **The Super + Space menu** hides 4.6's "Reboot to BIOS" stand-in, which
  Omarchy only shows while Alt is held.
- **Your dock settings are kept.** The installer no longer replaces the
  `dock` part of `~/.config/omarchy/shell.json`, so the dock keeps the setting
  4.6's update gives it (hidden until the pointer reaches the edge).
- **Hidden indicators still show** when you hover the clock, though 4.6
  removed the bar setting they used; Pebble keeps its own.

### Optional apps

These are wired up if they're installed and skipped if not:

- **Snip** for screenshots and recording (Super + Ctrl + 3/4, Alt + Print).
- **flea** as the file manager (Super + Shift + F).
- **Voxtype** for Softly dictation.
- **Brave** for the four-finger tab swipes.

### Test multi-monitor workspaces

Omarchy 4.5 gives every monitor its own workspaces 1–10, numbered in blocks
(1–10, 11–20, …). The workspaces widget follows the monitor its bar is on, so
each rail marks that monitor's current workspace even while another monitor has
focus.

`tests/multi-monitor-workspaces.sh` checks this without touching your session.
It starts a nested Hyprland in a temporary home, adds a virtual second monitor,
runs only the Pebble bar and the workspaces widget, and switches the two
monitors to different workspaces. It checks Hyprland's workspace on each
monitor, then finds the active chip in each rail's screenshot and checks that it
sits on that monitor's own workspace (a rail that follows the other monitor, or
a stale widget that shows no chip on 11–20, fails). Your theme state is copied
into the test home, not linked.

```bash
./tests/multi-monitor-workspaces.sh
```

It needs Hyprland, `grim`, `jq`, ImageMagick and Quickshell (all part of
Omarchy), prints the screenshot folder (with `chips.txt`, where it found each
chip), and leaves your real shell, config and state alone.

## Make it yours

**Language.** On Omarchy versions with Italian language support, press
`Super + Ctrl + Alt + L` or open **Quick controls → Language** to choose
**Italiano** or **English**. This changes the Omarchy language for the desktop
and newly launched apps. Omarchy restarts the shell when you switch.
The full list of languages remains available in Omarchy’s Setup menu.

Pebble translates its bundled panels, settings, menu and Fastfetch dashboard
when Italian is selected. You can still search the menu and emoji picker in
English. Missing translations fall back to English. The four external plugins
manage their own translations.

**Name.** The menu title and the fastfetch heading read one setting. Add this to `~/.config/omarchy/extensions/omarchy-menu.jsonc`:

```jsonc
{
  "root": { "label": "Pixel", "title": "PIXEL" }
}
```

Without it, both say OMARCHY. The big fastfetch logo is Omarchy's own `~/.config/omarchy/branding/about.txt`, so replace that file to change the logo.

**Bar layout.** `~/.config/omarchy/shell.json` decides which widgets sit where. Remove any widgets you don't want, such as `denon.agents`.

**Look.** Open the Studio drawer in the bar to change glass, depth and motion. Its panels write `hypr/glass.lua` and `hypr/recessed_windows.lua` for you.

## Undo

```bash
./uninstall.sh
```

It lists what it will do and asks once. Each bundled path comes back from its first install backup in `~/.config/omarchy-dotfiles-backup/`. Paths that had no original are removed. The optional GTK integration is removed too. Preferences you saved later, including custom Shape presets, stay in your home folder. The dots as they were are kept in a new `...-uninstall` folder there, so you can change your mind. Hello Lock, Theme Studio, Tricky Tiles and Softly stay installed; the script prints the commands to remove them. `./uninstall.sh --list` only shows the plan.

By hand instead: copy the files from `~/.config/omarchy-dotfiles-backup/<time>/` back into your home folder, then run `hyprctl reload && omarchy restart shell`. To drop a single plugin: `omarchy plugin disable <id>`.

## Notes

- This update was checked on Omarchy 4.5. It carries forward the 4.6 dock, menu, gesture and multi-monitor compatibility changes. The full desktop still needs a fresh 4.6 session check.
- The clipboard picker uses Omarchy’s capture scripts and existing local history file. The Wi-Fi password copy action marks the clipboard as sensitive.

- Built and used on one laptop (Zenbook 14), on Omarchy 4.0.6 and then 4.5.0. The 4.5 per-monitor workspace indicator is tested against a virtual second monitor with `tests/multi-monitor-workspaces.sh`; multiple physical monitors are still worth a quick look.
- If a second monitor has no marked workspace after updating, the installed widget is probably stale: re-run `./install.sh` (it backs up first) and restart the shell. The pre-4.5 widget only knows workspaces 1–10, so a monitor on 11–20 shows no active chip.
- The Touchpad drawer finds your touchpad automatically. If it picks the wrong one, set `TOUCHPAD_DEVICE` to the name shown by `hyprctl devices`.
- `denon.agents` replaces Omarchy's Codex usage reader with one that fixes a read timeout. Remove `~/.local/bin/denon-agent-usage-update` to go back to the stock reader.

## Credits

- Most panels started as clones of Omarchy's built-in plugins (`omarchy plugin clone`). Omarchy is MIT licensed; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Icons in `denon.menu/icons` and `denon.tray/icons` are from [Lucide](https://lucide.dev) (ISC).
- Themes and wallpapers belong to their creators.

## Testing against a new Omarchy

After an Omarchy update, run this from an Omarchy desktop. It installs these dots into a throwaway home, starts the real desktop with them in a sandbox, opens the panels and fails on anything that broke. Your own setup is left alone.

```bash
tests/full-desktop.sh
tests/multi-monitor-workspaces.sh
```

## License

MIT. See [LICENSE](LICENSE).

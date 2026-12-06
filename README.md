# Tabarchy

*Tab-a-key.* A macOS-style app switcher for [Omarchy](https://omarchy.org): hold Super, tap Tab,
let go.

A strip of your running apps opens in the middle of the screen, most recently used first, with
the app you were in before this one already selected. Keep tapping Tab to move along it, add
Shift to go back, and let go of Super to switch. A quick Super+Tab goes straight back to the last
app without the strip ever showing.

Icons come from the same place the Omarchy dock gets them, so an app looks the same in both.

## Keys

| Keys | What it does |
|---|---|
| Super+Tab / Super+Shift+Tab | Switch apps (every workspace, like macOS) |
| Alt+Tab / Alt+Shift+Tab | Switch windows on this workspace only |
| Super+` while switching | Show one icon per window instead of per app, and back |
| Tab / Shift+Tab or the scroll wheel | Move along the apps |
| ↓ / ↑ | Down into the selected app's row of windows, and back up to the apps |
| ← / → | Along the window row when in it, otherwise along the apps |
| Hover, then let go | Switch to the app under the pointer |
| Return or a click | Switch now |
| Escape or a click outside | Close without switching |

An app with more than one window shows how many in a badge. When it is selected, a second row
pops up under it with a preview of each of its windows, newest first, with title and workspace.
Letting go on the app switches to its most recent window; move onto a window (mouse, or ↓ then
← / →) and let go to switch to that one instead. The selected app has an outline in the theme's
accent colour; while a window is picked, the app keeps only the outline and the window carries
the highlight, and a line under the row gives the full title of the window you'd switch to. A
window that can't be captured (minimized out of sight) shows the app's icon.

While a Super+Tab switch is in progress, Super+arrows, Super+click and Super+scroll go to the
strip instead of moving focus, dragging windows and changing workspace. They go back the moment
you let go of Super.

On a Mac keyboard running Omarchy, Super is ⌘ and Alt is Option.

Tabarchy replaces three Omarchy bindings: Super+Tab and Super+Shift+Tab (next and previous
workspace) and Alt+Tab / Alt+Shift+Tab (cycle windows). Super+Ctrl+Tab (former workspace),
Super+1–9 and Super+scroll still change workspace. Super+` still opens the Quake console when
you aren't switching.

## Install

Tabarchy is an Omarchy shell plugin.

```bash
omarchy plugin add https://github.com/<owner>/tabarchy --enable
omarchy restart shell
```

Then load its key bindings from `~/.config/hypr/bindings.lua`:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/tabarchy/hypr/tabarchy.lua")
```

From a clone: `tools/install-local.sh` copies it into `~/.config/omarchy/plugins/tabarchy`,
enables it, restarts the shell, and installs the post-update check below.

### After Omarchy updates

`tools/check-after-update.sh`, installed as an Omarchy `post-update` hook
(`~/.config/omarchy/hooks/post-update.d/tabarchy-check.hook`), runs after every
`omarchy update`. It stays silent unless something is wrong, and then sends a desktop
notification saying what. It checks that:

- the plugin is still installed, valid, enabled and loaded;
- the Super+Tab bindings are active;
- the few pieces of Omarchy's dock code Tabarchy copies for app matching and icons are unchanged.

Run it by hand at any time. It never fails the update.

To remove it, delete the `dofile` line and run `omarchy plugin remove tabarchy` (or
`tools/install-local.sh --remove`, which also removes the post-update check).

## Settings

In `~/.config/omarchy/shell.json`, on Tabarchy's entry in `plugins`:

```json
{ "id": "tabarchy", "grouping": "app", "scope": "all",
  "workspaceGrouping": "window", "workspaceScope": "workspace" }
```

| Key | Values | Default | For |
|---|---|---|---|
| `grouping` | `app`, `window` | `app` | Super+Tab |
| `scope` | `all`, `monitor`, `workspace` | `all` | Super+Tab |
| `workspaceGrouping` | `app`, `window` | `window` | Alt+Tab |
| `workspaceScope` | `all`, `monitor`, `workspace` | `workspace` | Alt+Tab |
| `revealDelay` | milliseconds, 0–2000 | `250` | How long the modifier is held before the strip shows |

Changes apply the next time the strip opens.

## How it works

- `Tabarchy.qml` is a shell service. It keeps a focus history (seeded from Hyprland's at start),
  builds the strip from Hyprland's windows, and shows it in an Omarchy overlay.
- `hypr/tabarchy.lua` binds the keys. They reach the service through Hyprland's global
  dispatcher (`hl.dsp.global("tabarchy:…")`), so a key press starts no process. While a switch is
  in progress, a Hyprland timer watches the modifier with `hl.is_key_down` and switches the moment
  it is let go, however short the tap. Hyprland's release binds and the strip's own key handler
  are fallbacks.
- It declares the `menu` kind to get the shell's icon library; `Summon.qml` is that kind's entry
  point (`omarchy-shell shell summon tabarchy` opens the strip).
- Scripts and testing: `omarchy-shell tabarchy next all|workspace`, `prev …`, `commit`,
  `cancel`, `toggleGrouping`, `expand` / `collapse` (into and out of the window row), `left` /
  `right`, `status`.

Tests for the switching logic: `node tests/model.test.js`.

## License

MIT. See `LICENSE` and `THIRD_PARTY_NOTICES.md`.

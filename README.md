# Tabanarchy

*Tab-anarchy.* A macOS-style app switcher for [Omarchy](https://omarchy.org): hold Super, tap
Tab, let go. And since Omarchy is pronounced *"Omachee"*, this is, of course, *"Tabanachee"*.
We don't make the rules.

![Tabanarchy in use: hold Super and tap Tab for a strip of apps, the key above Tab goes back, Down and Right pick one of an app's windows, a click picks an app, ? shows the keys and the version, and the strip changes with the theme](preview.gif)

Not affiliated with or endorsed by Omarchy or Apple.

Listed on the [Omarchy plugin marketplace](https://plugins.omarchy.org/plugin.html?id=tabanarchy).

**Status: beta.** Tested on a laptop and on a desktop with multiple monitors, both
running Omarchy 4.6 with Hyprland 0.57.2. Reports from other setups are welcome (see [CONTRIBUTING.md](CONTRIBUTING.md)).

## What it does

- **Hold Super and tap Tab:** a strip of your running apps opens in the middle of the screen,
  most recently used first, with the app you were in before this one already selected. Keep
  tapping Tab to move along it, add Shift (or press \` instead of Tab) to go back, as on a Mac,
  and let go of Super to switch.
- **A quick Super+Tab** goes straight back to the last app, without the strip ever showing.
- **Apps with several windows** show how many in a badge. Select one and a second row pops up
  under it with a preview of each window, its title and its workspace, and a line with the full
  title of the window you'd switch to. Letting go on the app goes to its most recent window;
  letting go on a window goes to that one.
- **The mouse works too:** hover over an app or window and let go of Super, or click it.
- **Forgot a key?** Press `?` while the strip is open: the main keys and the version you're
  running appear above it, along with a note if an update is waiting for your next login.
- **Alt+Tab** is the same strip for the windows on the current workspace.
- **It wears your theme.** The strip has no colours or icons of its own: background, border, text,
  accent and font come from your Omarchy theme, and the icons from the same place the Omarchy dock
  gets them. Switch theme and it changes too.

On a Mac keyboard running Omarchy, Super is ⌘ and Alt is Option.

## Keys

| Keys | What it does |
|---|---|
| Super+Tab / Super+Shift+Tab | Switch apps (every workspace, like macOS) |
| Alt+Tab / Alt+Shift+Tab | Switch windows on this workspace only |
| *While the strip is open, Super still held:* | |
| Tab / Shift+Tab or the scroll wheel | Move along the apps |
| \` | Back, like Shift+Tab (as on macOS). During Alt+Tab, Alt+\` goes back too |
| ↓ / ↑ | Down into the selected app's row of windows, and back up to the apps |
| ← / → | Along the window row when in it, otherwise along the apps |
| Hover, then let go | Switch to the app or window under the pointer |
| Return or a click | Switch now |
| ? (or /) | Show or hide the main keys and the running version |
| Escape or a click outside | Close without switching |

## What it changes in Omarchy

Tabanarchy is built to sit on top of a stock Omarchy and come off cleanly. It edits no Omarchy
file and takes over only these keys:

| Keys | Omarchy's default | With Tabanarchy |
|---|---|---|
| Super+Tab, Super+Shift+Tab | Next / previous workspace | Switch apps |
| Alt+Tab, Alt+Shift+Tab | Cycle windows | Switch windows on this workspace (can be turned off, below) |

Everything else stays as Omarchy has it, including your own bindings. Super+Ctrl+Tab (former
workspace), Super+1–9 and Super+scroll still change workspace, Super+\` is still the Quake
console, and Super+/ still changes the monitor scaling.

**During a switch only**, while Super is held with the strip open, a Hyprland submap gives the
strip Super+\`, Super+arrows, Super+click and Super+scroll. Your bindings for those keys aren't
removed or changed, just set aside until you let go of Super.

To keep Alt+Tab as Omarchy has it, put this line before the loader lines (see Install):

```lua
TABANARCHY = { alt_tab = false }
```

## Requirements

- Omarchy 4.6 or later: the Quickshell-based Omarchy shell (plugins) and the Lua Hyprland
  config (`~/.config/hypr/bindings.lua`).
- Hyprland 0.57 or later.

## Install

1. Add the plugin and enable it:

   ```bash
   omarchy plugin add https://github.com/acmccubbin/tabanarchy --enable
   ```

2. Load its key bindings. A plugin can't add keys to Hyprland itself, so this command adds three
   lines to the end of `~/.config/hypr/bindings.lua`. It keeps a copy of the file first, and puts
   it back if Hyprland reports a new error.

   ```bash
   ~/.config/omarchy/plugins/tabanarchy/tools/setup
   ```

3. Optional: have Omarchy check Tabanarchy after each update (see Good to know).

   ```bash
   omarchy hook install post-update ~/.config/omarchy/plugins/tabanarchy/tools/tabanarchy-update-check
   ```

You only do this once: updates need none of it again.

Rather edit `bindings.lua` yourself? Instead of step 2, add these lines at its end. The check
keeps your Hyprland config loading even if the plugin is removed later. Hyprland reloads on save;
`hyprctl configerrors` should print nothing.

```lua
local tabanarchy = os.getenv("HOME") .. "/.config/omarchy/plugins/tabanarchy/hypr/tabanarchy.lua"
local present = io.open(tabanarchy)
if present then present:close() dofile(tabanarchy) end
```

Update with `omarchy plugin update tabanarchy`. The new version starts running the next time you
log in; until then the shell keeps the old one. `omarchy restart shell` starts it sooner, but see
"Restarting the shell" under Good to know first. Not sure which one is running? Press `?` in the
strip.

From a clone instead: `tools/install-local.sh` copies the plugin into
`~/.config/omarchy/plugins/tabanarchy`, enables it, restarts the shell and installs the update
check. A copy from GitHub that was installed before is kept beside it, as
`.tabanarchy.bak.<date>`. Then run `tools/setup` for the keys.

## Settings

In `~/.config/omarchy/shell.json`, on Tabanarchy's entry in `plugins`:

```json
{ "id": "tabanarchy", "grouping": "app", "scope": "all",
  "workspaceGrouping": "window", "workspaceScope": "workspace", "revealDelay": 250 }
```

| Key | Values | Default | For |
|---|---|---|---|
| `grouping` | `app`, `window` | `app` | Super+Tab: one icon per app or per window |
| `scope` | `all`, `monitor`, `workspace` | `all` | Super+Tab: which windows it offers |
| `workspaceGrouping` | `app`, `window` | `window` | Alt+Tab |
| `workspaceScope` | `all`, `monitor`, `workspace` | `workspace` | Alt+Tab |
| `revealDelay` | milliseconds, 0–2000 | `250` | How long Super is held before the strip shows |

Changes apply the next time the strip opens.

## Good to know

- **After Omarchy updates:** `tools/tabanarchy-update-check` checks that the plugin is still
  installed, enabled and loaded, that the Super+Tab bindings are active, and that the few pieces
  of Omarchy's dock code Tabanarchy copies (app matching and icons) haven't changed. As a
  post-update hook it stays silent unless something is wrong, then sends a notification saying
  what. It never fails the update. Run it by hand at any time.
- **Restarting the shell** can take minutes on Omarchy 4.6.1 and earlier if the shell has been
  running for a day or more, and can leave you without a bar
  ([omarchy#19408](https://github.com/omacom/omarchy/issues/19408), with or without plugins).
  Your windows are safe. This waits for the old shell to finish and starts a new one:

  ```bash
  while pgrep -f '^quickshell .*/shell$' >/dev/null; do sleep 1; done
  hyprctl dispatch 'hl.dsp.exec_cmd("omarchy-launch-shell")'
  ```

- **Previews** are stills taken when the window row appears. A window that can't be captured,
  such as a minimized one, shows its app's icon.
- **Minimized windows** (Omarchy's `special:minimized` workspace) are offered by Super+Tab, as
  macOS offers minimized apps, and come back to the current workspace when chosen.

## Uninstall

1. `~/.config/omarchy/plugins/tabanarchy/tools/setup --remove` takes the loader lines out of
   `~/.config/hypr/bindings.lua` (or delete them yourself, and any `TABANARCHY = …` line).
   Omarchy's own bindings are back at once.
2. `omarchy plugin remove tabanarchy`
3. If you installed the update check:
   `rm ~/.config/omarchy/hooks/post-update.d/tabanarchy-update-check`

`tools/install-local.sh --remove` does steps 2 and 3 for a copy it installed.

## How it works

- `Tabanarchy.qml` is a shell service. It keeps a focus history (seeded from Hyprland's at
  start), builds the strip from Hyprland's windows, and shows it in an Omarchy overlay.
- `hypr/tabanarchy.lua` binds the keys. They reach the service through Hyprland's global
  dispatcher (`hl.dsp.global("tabanarchy:…")`), so a key press starts no process. While a switch
  is in progress, a Hyprland timer watches the modifier with `hl.is_key_down`, switches the
  moment it is let go, however short the tap, and leaves the submap. Hyprland's release binds
  and the strip's own key handler are fallbacks.
- **The lock screen:** the strip opens, shows previews and switches only once Omarchy's lock service
  says the session is unlocked. It is asked (`omarchy-shell lock isLocked`, a few milliseconds) when
  the strip opens, four times a second while it is open, and before switching. If the screen locks,
  or no answer comes, the strip closes.
- It declares the `menu` kind to get the shell's icon library; `Summon.qml` is that kind's
  entry point (`omarchy-shell shell summon tabanarchy` opens the strip).
- Scripts and testing: `omarchy-shell tabanarchy next all|workspace`, `prev …`, `commit`,
  `cancel`, `toggleGrouping`, `expand` / `collapse` (into and out of the window row),
  `left` / `right`, `toggleHelp`, `status` (includes the running and the installed version),
  `debug on|off` (a log in `journalctl --user -t omarchy-shell`, until the shell restarts).

Tests: `node tests/model.test.js` (the switching logic), `bash tests/setup.test.sh`
(`tools/setup`) and `bash tests/install-local.test.sh` (`tools/install-local.sh`).

## How it was made

Written with substantial help from an AI coding assistant (Claude), under human direction and
testing.

## Contributing

Reports and fixes are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Security problems: see
[SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

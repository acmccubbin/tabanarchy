# Changelog

## 0.4.3 (2026-12-21)

- `tools/install-local.sh` keeps the installed copy out of reach of its own cleanup until the new one
  is in place, so a failed or interrupted install can't lose it.

## 0.4.2 (2026-12-21)

From the plugin marketplace's review:

- `tools/setup` replaces `bindings.lua` in one step or not at all, and leaves it alone if something
  else changes it in the meantime, also when putting it back after a Hyprland error.
- `tools/install-local.sh` validates the new copy before touching the installed one, keeps an
  installed copy it didn't make itself, and never replaces or removes an update hook, plugin folder
  or link that isn't Tabanarchy's.
- The debug log is switched with `omarchy-shell tabanarchy debug on` (or `off`) instead of a marker
  file, which could be looked for in `/tmp`.

## 0.4.1 (2026-12-21)

- Nothing happens behind the lock screen: the strip opens, takes window previews and switches only
  while Omarchy's lock service says the session is unlocked, and closes if the screen locks. The
  keys never worked there, but an `omarchy-shell tabanarchy` call from a program did.

## 0.4.0 (2026-12-21)

- `tools/setup` loads the key bindings, so installing no longer means editing `bindings.lua` by
  hand. It keeps a copy of the file, puts it back if Hyprland reports a new error, and does nothing
  if the lines are already there. `tools/setup --remove` takes them out again.
  Already installed? There is nothing to do.

## 0.3.0 (2026-12-21)

- `?` (or `/`) while the strip is open shows the main keys and the running version above it. If an
  update is installed but not running yet, it says so.
- `omarchy-shell tabanarchy status` reports `version` (running) and `installedVersion` (on disk).
- The video, the README and the project page show it.

## 0.2.1 (2026-12-21)

No change to the switcher itself.

- Installing no longer asks for a shell restart: `omarchy plugin add ... --enable` is enough.
- The README says that an update starts running at the next login, and what to do if restarting
  the shell leaves you without a bar (an Omarchy bug, omarchy#19408).
- `tools/install-local.sh` copes with a shell that is slow to exit: it waits for it and then
  starts the new one. It also makes the shell look for new plugins before enabling Tabanarchy,
  so a first install works.
- The scripts in `tools/` are executable in a fresh clone.
- The project page shows a short video of Tabanarchy in use, with the keys and the mouse on
  screen, instead of the interactive pretend desktop. The README and the plugin marketplace get
  the same as `preview.gif`. `tools/make-media` films all three (and the page's link preview)
  from a pretend desktop with made-up apps (`tools/stage/`), running the plugin's own
  `Model.js` and strings.
- `"license": "MIT"` in the manifest, ready for the Omarchy plugin marketplace.

## 0.2.0 (2026-12-18)

- Super+` during a switch now goes back one app, as Cmd+` does in the macOS switcher (the same
  as Super+Shift+Tab). It no longer toggles between apps and windows: use Down for the selected
  app's windows, or set `grouping` to `window` in the plugin's settings. The
  `omarchy-shell tabanarchy toggleGrouping` command still works for scripts.
- During Alt+Tab, Alt+` goes back too.
- Outside a switch, Super+` is still Omarchy's Quake console.
- README and project page: the pronunciation, and testing on a multi-monitor desktop too.

## 0.1.0 (2026-12-06)

- Named Tabanarchy.
- Project page (`docs/`) with a working demo driven by the plugin's own `Model.js` and strings.
  `tools/sync-docs` fills its keys, settings and install steps from the README and checks the
  README's list of taken-over keys against `hypr/tabanarchy.lua`; CI runs it with `--check`.
- Non-intrusive on a stock Omarchy: the only global bindings are Super+Tab, Super+Shift+Tab,
  Alt+Tab and Alt+Shift+Tab (`TABANARCHY = { alt_tab = false }` leaves Alt+Tab alone). The keys
  the strip uses while Super is held (Super+`, arrows, click, scroll) are a Hyprland submap that
  exists only during a switch, so no other binding is unbound or recreated. The loader lines
  check the plugin is there, so removing it can't break the Hyprland config.
- First version: Super+Tab app switcher strip, Alt+Tab for the windows on this workspace,
  Super+` to switch between apps and windows while it is open.
- A quick tap switches straight back without showing the strip; a second Tab shows it at once.
- The selected app has a solid outline in the theme's accent colour, a tint, and a slightly larger
  icon.
- Apps with several windows show a count badge and, when selected, a second row under them with
  a preview of each window (newest first, title and workspace, a notch pointing at the app).
  Letting go on the app goes to its most recent window; on a window, to that window. Down/Up
  move into and out of the row, Left/Right along it.
  A line under the row gives the full title of the window letting go switches to.
- Hover selects only after the mouse moves, so a strip opening under a resting pointer keeps the
  keyboard's selection.
- `tools/tabanarchy-update-check`, installed as an Omarchy post-update hook: silent unless the
  plugin, its bindings, or the dock code it copies changed.
- Mouse while switching: hover selects, a click switches (outside: closes), the wheel moves the
  selection.
- Settings in the plugin's `shell.json` entry: `grouping`, `scope`, `workspaceGrouping`,
  `workspaceScope`, `revealDelay`.

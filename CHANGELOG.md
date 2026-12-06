# Changelog

## 0.1.0 (unreleased)

- First version: Super+Tab app switcher strip, Alt+Tab for the windows on this workspace,
  Super+` to switch between apps and windows while it is open.
- A quick tap switches straight back without showing the strip; a second Tab shows it at once.
- The selected app has a solid outline in the theme's accent colour, a tint, and a slightly larger
  icon.
- Apps with several windows show a count badge and, when selected, a second row under them with
  a preview of each window (newest first, title and workspace, a notch pointing at the app).
  Letting go on the app goes to its most recent window; on a window, to that window. Down/Up
  move into and out of the row, Left/Right along it; Super+arrows are borrowed while switching.
  A line under the row gives the full title of the window letting go switches to.
- Hover selects only after the mouse moves, so a strip opening under a resting pointer keeps the
  keyboard's selection.
- `tools/check-after-update.sh`, installed as an Omarchy post-update hook: silent unless the
  plugin, its bindings, or the dock code it copies changed.
- Mouse while switching: hover selects, a click switches (outside: closes), the wheel moves the
  selection. Super+drag and Super+scroll are borrowed only during a switch.
- Settings in the plugin's `shell.json` entry: `grouping`, `scope`, `workspaceGrouping`,
  `workspaceScope`, `revealDelay`.

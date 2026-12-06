# Changelog

## 0.1.0 (unreleased)

- First version: Super+Tab app switcher strip, Alt+Tab for the windows on this workspace,
  Super+` to switch between apps and windows while it is open.
- A quick tap switches straight back without showing the strip; a second Tab shows it at once.
- The selected app has a solid outline in the theme's accent colour, a tint, and a slightly larger
  icon.
- Apps with several windows show a count badge; Down opens the app into its windows (newest
  first, titles underneath), Up goes back. Super+arrows are borrowed during a switch.
- Hover selects only after the mouse moves, so a strip opening under a resting pointer keeps the
  keyboard's selection.
- `tools/check-after-update.sh`, installed as an Omarchy post-update hook: silent unless the
  plugin, its bindings, or the dock code it copies changed.
- Mouse while switching: hover selects, a click switches (outside: closes), the wheel moves the
  selection. Super+drag and Super+scroll are borrowed only during a switch.
- Settings in the plugin's `shell.json` entry: `grouping`, `scope`, `workspaceGrouping`,
  `workspaceScope`, `revealDelay`.

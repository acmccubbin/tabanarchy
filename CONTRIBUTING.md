# Contributing

Thanks for looking. Tabanarchy is small and young, so the most useful help right now is
**trying it on your Omarchy setup and saying how it went.**

## Reports

Open an issue with:

- your Omarchy and Hyprland versions: `omarchy version` and `hyprctl version | head -1`;
- your Tabanarchy version (press `?` in the open strip, or `omarchy-shell tabanarchy status`);
- your monitors, if more than one (`hyprctl monitors`), and keyboard layout if not US;
- what you did, what you expected, and what happened;
- the log: `journalctl --user -t omarchy-shell -b | grep -i tabanarchy`, and
  `hyprctl configerrors` (look it over for anything private first);
- the output of `tools/tabanarchy-update-check` from the installed plugin.

"It works on my setup" is a welcome report too.

Security problems: see [SECURITY.md](SECURITY.md), not a public issue.

## Changes

- Open an issue first for anything bigger than a fix, so we can agree on the shape.
- Keep it non-intrusive: no edits to Omarchy's files, no new global key bindings beyond the ones
  listed under "What it changes in Omarchy" in the README, and anything that only matters during
  a switch goes in the submap.
- Logic that can live outside QML goes in `Model.js` with a test in `tests/model.test.js`. Run
  `node tests/model.test.js`, `bash tests/setup.test.sh` and `bash tests/install-local.test.sh`
  before a pull request; CI runs them too, with shellcheck and the JSON checks.
- Text shown on screen goes through `i18n/en.json`, and displayed text uses
  `textFormat: Text.PlainText`: window titles come from other programs.
- The README is the source for the project page: after changing it, `Model.js` or
  `i18n/en.json`, run `tools/sync-docs` (CI checks it). If the strip looks different, re-film
  `preview.gif`, the page's video and its link preview with `tools/make-media` (needs Chromium
  and ffmpeg; it films a pretend desktop with made-up apps, in `tools/stage/`).
- Say how you tested it. Key handling needs real key presses: virtual keyboards (`wtype`) don't
  trigger Hyprland binds, so the tests can't see it.
- AI-assisted changes are fine (Tabanarchy itself is written that way): say so in the pull
  request, and make sure you understand and have tested what you submit.

By contributing, you agree your work is released under the project's MIT license.

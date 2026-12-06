# Security

## Reporting a vulnerability

Please report security problems privately, not in a public issue: on GitHub, open the
**Security** tab of this repository and choose **Report a vulnerability**. Include what you
found, how to reproduce it, and what it lets someone do.

This is a one-person project maintained in spare time. I'll acknowledge reports as soon as I
can and keep you posted on a fix. Only the latest release is supported.

## What counts

Tabanarchy runs inside the Omarchy shell as your user, and its key bindings run inside
Hyprland's Lua config. Worth reporting:

- anything that lets **another program or user** make Tabanarchy run commands, read or write
  files, or crash the shell: through window titles or app ids, desktop entries, `shell.json`,
  its `omarchy-shell` IPC target, or anything else it reads;
- anything that leaves the keyboard stuck in Tabanarchy's Hyprland submap, or takes keys it
  doesn't list in the README.

Not a vulnerability: **Omarchy shell plugins are unsandboxed code by design.** Anyone who can
change the plugin's files or your Hyprland config can run code as you. Review a plugin before
you add it, as `omarchy plugin add` warns.

Problems in Omarchy, the Omarchy shell or Hyprland themselves belong upstream:
[omacom/omarchy](https://github.com/omacom/omarchy), [hyprwm/Hyprland](https://github.com/hyprwm/Hyprland).

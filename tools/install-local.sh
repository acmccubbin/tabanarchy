#!/bin/bash
# Copy the plugin into the Omarchy shell's plugin folder.
#   tools/install-local.sh          install or update
#   tools/install-local.sh --remove remove it and its post-update check (the key
#                                   bindings line stays; see README)
# The shell loads plugins at login, so this copies rather than symlinks: the
# plugin then works whether or not the folder it came from is reachable.
set -euo pipefail

src=$(cd "$(dirname "$0")/.." && pwd)
dest="$HOME/.config/omarchy/plugins/tabanarchy"

if [[ ${1:-} == "--remove" ]]; then
  omarchy plugin remove tabanarchy --yes
  rm -f "$HOME/.config/omarchy/hooks/post-update.d/tabanarchy-update-check"
  exit 0
fi

mkdir -p "$dest"
rsync -a --delete \
  --include='/manifest.json' --include='/*.qml' --include='/*.js' \
  --include='/i18n/***' --include='/hypr/***' --include='/LICENSE' --include='/README.md' \
  --exclude='*' \
  "$src/" "$dest/"

omarchy plugin validate "$dest"
if ! jq -e '.plugins // [] | map(select(.id == "tabanarchy")) | length > 0' "$HOME/.config/omarchy/shell.json" >/dev/null; then
  # The shell doesn't know a brand-new plugin until it has looked again.
  omarchy-shell shell rescanPlugins >/dev/null
  for _ in {1..40}; do
    omarchy plugin list --json | jq -e 'any(.[]; .id == "tabanarchy")' >/dev/null && break
    sleep 0.1
  done
  omarchy plugin enable tabanarchy
fi
# After every omarchy update, check that it still works (silent unless not).
hook_dir="$HOME/.config/omarchy/hooks/post-update.d"
mkdir -p "$hook_dir"
install -m 755 "$src/tools/tabanarchy-update-check" "$hook_dir/tabanarchy-update-check"
echo "Installed to $dest"
echo "Installed the post-update check: $hook_dir/tabanarchy-update-check"

shell_answers() { omarchy-shell shell ping >/dev/null 2>&1; }
old_shell_running() { pgrep -u "$UID" -f '^quickshell .*/shell$' >/dev/null; }

# A shell that has run for days can take minutes to exit. Omarchy 4.6.1 gives up
# before that and leaves no shell at all (omacom/omarchy#19408), so wait for the
# old one to finish and start the new one here. Nothing is killed.
finish_restart() {
  local start_shell='hl.dsp.exec_cmd("omarchy-launch-shell")'
  local limit=$((SECONDS + ${TABANARCHY_RESTART_WAIT:-900}))

  echo "The old shell is still exiting; waiting for it. Your windows are safe."
  while old_shell_running; do
    if (( SECONDS >= limit )); then
      echo "It still hasn't exited. Once it has, start the new shell with:" >&2
      echo "  hyprctl dispatch '$start_shell'" >&2
      return 1
    fi
    sleep 1
  done

  # Over SSH there is no Hyprland session in the environment: use the newest.
  if [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
    HYPRLAND_INSTANCE_SIGNATURE=$(find "${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr" -mindepth 1 -maxdepth 1 \
      -type d -printf '%T@ %f\n' | sort -n | tail -n 1 | cut -d' ' -f2-)
    export HYPRLAND_INSTANCE_SIGNATURE
  fi
  hyprctl dispatch "$start_shell" >/dev/null
  for _ in {1..60}; do
    shell_answers && return 0
    sleep 1
  done
  echo "The new shell didn't start; see: journalctl --user -t omarchy-shell" >&2
  return 1
}

# A running service plugin isn't swapped out by hot reload.
if ! omarchy restart shell; then
  if shell_answers; then
    # Omarchy won't restart it while the screen is locked, for one.
    echo "The shell wasn't restarted; the new version runs from your next login." >&2
    exit 1
  fi
  finish_restart
fi
echo "The shell is running the new version."

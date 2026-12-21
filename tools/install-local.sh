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

plugins=$(dirname "$dest")
hook_dir="$HOME/.config/omarchy/hooks/post-update.d"
hook="$hook_dir/tabanarchy-update-check"

fail() { echo "install-local: $*" >&2; exit 1; }

# Is the hook of that name this project's? Every version has the same second line.
our_hook() {
  [[ -f $hook && ! -L $hook ]] &&
    [[ $(sed -n 2p "$hook") == "$(sed -n 2p "$src/tools/tabanarchy-update-check")" ]]
}
hook_exists() { [[ -e $hook || -L $hook ]]; }

# Only ever replace or remove Tabanarchy.
if [[ -L $dest ]]; then
  fail "$dest is a link to $(readlink "$dest"); remove it first"
elif [[ -e $dest && $(jq -r '.id' "$dest/manifest.json" 2>/dev/null) != tabanarchy ]]; then
  fail "$dest holds something other than Tabanarchy; it was left alone"
fi

if [[ ${1:-} == "--remove" ]]; then
  omarchy plugin remove tabanarchy --yes
  if our_hook; then
    rm -f -- "$hook"
  elif hook_exists; then
    echo "Left alone, as it isn't Tabanarchy's: $hook"
  fi
  exit 0
fi

# Copy to a private folder outside the plugin folder and validate that; what is
# installed isn't touched until the copy is known to be good.
mkdir -p "$plugins"
stage=$(mktemp -d "$HOME/.config/omarchy/.tabanarchy-install.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
new="$stage/tabanarchy"
mkdir "$new"
rsync -a \
  --include='/manifest.json' --include='/*.qml' --include='/*.js' \
  --include='/i18n/***' --include='/hypr/***' --include='/LICENSE' --include='/README.md' \
  --exclude='*' \
  "$src/" "$new/"
touch "$new/.local-copy"   # made here, so the next install may delete it
omarchy plugin validate "$new"

if [[ -e $dest ]]; then
  # The old copy waits beside the plugin, named as omarchy plugin remove does and
  # out of the cleanup's reach, until the new one is in place.
  old="$plugins/.tabanarchy.bak.$(date -u +%Y%m%d%H%M%S)"
  while [[ -e $old || -L $old ]]; do old+=".1"; done
  mv -T -- "$dest" "$old"
  if ! mv -T -- "$new" "$dest"; then
    mv -T -- "$old" "$dest" || fail "couldn't put the new copy in place, nor the old one back; the old one is $old"
    fail "couldn't put the new copy in place; the old one is back"
  fi
  if [[ -e $old/.local-copy ]]; then
    rm -rf -- "$old"
  else
    # From GitHub, or changed by hand.
    echo "The copy that was installed is now $old"
  fi
else
  mv -T -- "$new" "$dest"
fi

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
echo "Installed to $dest"
if hook_exists && ! our_hook; then
  echo "Left alone, as it isn't Tabanarchy's: $hook" >&2
else
  mkdir -p "$hook_dir"
  install -m 755 "$src/tools/tabanarchy-update-check" "$stage/hook"
  mv -fT -- "$stage/hook" "$hook"
  echo "Installed the post-update check: $hook"
fi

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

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
  omarchy plugin enable tabanarchy
fi
# A running service plugin isn't swapped out by hot reload.
omarchy restart shell
# After every omarchy update, check that it still works (silent unless not).
hook_dir="$HOME/.config/omarchy/hooks/post-update.d"
mkdir -p "$hook_dir"
install -m 755 "$src/tools/tabanarchy-update-check" "$hook_dir/tabanarchy-update-check"
echo "Installed to $dest"
echo "Installed the post-update check: $hook_dir/tabanarchy-update-check"

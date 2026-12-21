#!/bin/bash
# Tests for tools/setup, in a throwaway home with a stand-in hyprctl.
#   bash tests/setup.test.sh
# The helpers below run through check(), which shellcheck can't follow.
# shellcheck disable=SC2329
set -uo pipefail

setup="$(cd "$(dirname "$0")/.." && pwd)/tools/setup"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run" HYPRLAND_INSTANCE_SIGNATURE=test TABANARCHY_SETTLE=0
bindings="$HOME/.config/hypr/bindings.lua"
plugin="$HOME/.config/omarchy/plugins/tabanarchy/hypr"
mkdir -p "$work/bin"
# EDIT_AT_RELOAD: something else edits the file after setup has written it.
# FAKE_ERROR: an error once the loader is in; OLD_ERROR: one that was there all along.
cat >"$work/bin/hyprctl" <<'FAKE'
#!/bin/bash
[[ -z ${NO_HYPRLAND:-} ]] || exit 1
[[ $1 != reload || -z ${EDIT_AT_RELOAD:-} ]] || echo "-- edited" >>"$HOME/.config/hypr/bindings.lua"
if [[ $1 == configerrors ]]; then
  [[ -z ${OLD_ERROR:-} ]] || echo "$OLD_ERROR"
  if [[ -n ${FAKE_ERROR:-} ]] && grep -q 'tabanarchy.lua' "$HOME/.config/hypr/bindings.lua"; then echo "$FAKE_ERROR"; fi
fi
exit 0
FAKE
# setup runs sync on the new file just before it swaps it in: the moment for
# another program's edit (EDIT, REPLACE, RELINK) or a full disk (NO_SPACE).
cat >"$work/bin/sync" <<'FAKE'
#!/bin/bash
bindings="$HOME/.config/hypr/bindings.lua"
[[ -z ${NO_SPACE:-} ]] || exit 1
[[ -z ${EDIT:-} ]] || echo "-- edited" >>"$bindings"
[[ -z ${REPLACE:-} ]] || { cp "$bindings" "$bindings.tmp" && mv "$bindings.tmp" "$bindings"; }
[[ -z ${RELINK:-} ]] || ln -sfn "$RELINK" "$bindings"
exit 0
FAKE
chmod +x "$work/bin/hyprctl" "$work/bin/sync"
export PATH="$work/bin:$PATH"

failures=0
fresh() {   # fresh <contents>: a new home with that bindings.lua
  rm -rf "$HOME"
  mkdir -p "$HOME/.config/hypr" "$plugin"
  touch "$plugin/tabanarchy.lua"
  printf '%b' "$1" >"$bindings"
  cp "$bindings" "$work/original"
}
check() {   # check <name> <command...>
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
same() { cmp -s "$bindings" "$work/original"; }
loads() { [[ $(grep -c 'dofile(tabanarchy)' "$bindings") == 1 ]]; }
backups() { [[ $(find "$HOME/.config/hypr" -name 'bindings.lua.bak.*' | wc -l) == "$1" ]]; }
tidy() { [[ -z $(find "$work" -name '.tabanarchy-setup.*') ]]; }
quiet() { "$@" >/dev/null; }
fails() { ! "$@" >/dev/null 2>&1; }
readme_lines() { sed -n '/^local tabanarchy = /,/^if present/p' <(sed 's/^ *//' "$(dirname "$setup")/../README.md"); }

fresh 'o.bind("X")\n'
check "adds the loader" quiet bash "$setup"
check "the loader is there once" loads
check "a copy was kept" backups 1
bash "$setup" >/dev/null
check "a second run changes nothing" loads
check "and keeps no second copy" backups 1
bash "$setup" --remove >/dev/null
check "remove puts the file back exactly" same

fresh 'o.bind("X")'
bash "$setup" >/dev/null
check "no newline at the end: the loader gets its own line" grep -qx 'o.bind("X")' "$bindings"

fresh ''
bash "$setup" >/dev/null
check "an empty file works" loads

fresh "o.bind(\"X\")\n$(readme_lines)\no.bind(\"Y\")\n"
check "the README has the three lines" loads
bash "$setup" >/dev/null
check "pasted by hand: not added twice" loads
bash "$setup" --remove >/dev/null
check "pasted by hand: removed, the rest kept" test "$(cat "$bindings")" = $'o.bind("X")\no.bind("Y")'

fresh 'dofile("/x/tabanarchy/hypr/tabanarchy.lua")\n'
check "changed lines are left alone" fails bash "$setup" --remove
check "and the file is untouched" same

fresh 'o.bind("X")\n'
FAKE_ERROR="bad" check "a new Hyprland error fails" fails bash "$setup"
check "and the file is put back" same
OLD_ERROR="old" bash "$setup" >/dev/null 2>&1
check "an error that was already there doesn't count" loads

fresh 'o.bind("X")\n'
mv "$bindings" "$work/dotfile"
ln -s "$work/dotfile" "$bindings"
bash "$setup" >/dev/null
check "a link into dotfiles stays a link" test -L "$bindings"
check "and its file has the loader" loads

check "and nothing is left beside it" tidy
bash "$setup" --remove >/dev/null
check "remove works through the link" cmp -s "$work/dotfile" "$work/original"
check "and it is still a link" test -L "$bindings"

fresh 'o.bind("X")\n'
chmod 640 "$bindings"
bash "$setup" >/dev/null
check "the file keeps its permissions" test "$(stat -c %a "$bindings")" = 640

fresh 'o.bind("X")\n'
EDIT=1 check "an edit made meanwhile stops it" fails bash "$setup"
check "and that edit is kept" test "$(cat "$bindings")" = $'o.bind("X")\n-- edited'
check "and no copy or temporary file is left" backups 0
check "nor a folder" tidy
fresh 'o.bind("X")\n'
REPLACE=1 check "a file swapped in meanwhile stops it" fails bash "$setup"
check "and is left alone" same
fresh 'o.bind("X")\n'
echo "-- other" >"$work/other"
RELINK="$work/other" check "a link pointed elsewhere meanwhile stops it" fails bash "$setup"
check "and the other file is left alone" test "$(cat "$work/other")" = "-- other"

fresh 'o.bind("X")\n'
NO_SPACE=1 check "a failed write stops it" fails bash "$setup"
check "and the file is untouched" same
check "and nothing is left behind" tidy

fresh 'o.bind("X")\n'
FAKE_ERROR="bad" EDIT_AT_RELOAD=1 check "an error after someone else's edit fails" fails bash "$setup"
check "and that edit isn't undone" grep -qx -- '-- edited' "$bindings"
check "and the copy has the version from before" cmp -s "$(find "$HOME/.config/hypr" -name 'bindings.lua.bak.*')" "$work/original"

fresh 'o.bind("X")\n'
NO_HYPRLAND=1 bash "$setup" >/dev/null
check "works without Hyprland running" loads

fresh 'o.bind("X")\n'
rm "$plugin/tabanarchy.lua"
check "refuses when the plugin isn't installed" fails bash "$setup"
check "and changes nothing" same

if ((failures)); then echo "$failures failed"; else echo "all passed"; fi
exit $((failures > 0))

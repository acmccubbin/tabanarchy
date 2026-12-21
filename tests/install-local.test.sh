#!/bin/bash
# Tests for tools/install-local.sh, in a throwaway home with stand-ins for
# Omarchy's commands.
#   bash tests/install-local.test.sh
# The helpers below run through check(), which shellcheck can't follow.
# shellcheck disable=SC2329
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
installer="$root/tools/install-local.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run" HYPRLAND_INSTANCE_SIGNATURE=test
plugins="$HOME/.config/omarchy/plugins"
dest="$plugins/tabanarchy"
hook="$HOME/.config/omarchy/hooks/post-update.d/tabanarchy-update-check"

mkdir -p "$work/bin"
# INVALID: the new copy doesn't validate.
cat >"$work/bin/omarchy" <<'FAKE'
#!/bin/bash
case "$1 $2" in
  "plugin validate") [[ -z ${INVALID:-} && -f $3/manifest.json ]] ;;
  "plugin remove") rm -rf "$HOME/.config/omarchy/plugins/tabanarchy" ;;
esac
FAKE
printf '#!/bin/bash\nexit 0\n' >"$work/bin/omarchy-shell"
cp "$work/bin/omarchy-shell" "$work/bin/hyprctl"
# NO_PUBLISH: the new copy can't be moved into place; NO_RESTORE: nor the old one
# back; KILLED: the installer is killed between the two moves.
real_mv=$(command -v mv)
cat >"$work/bin/mv" <<FAKE
#!/bin/bash
if [[ \${*: -1} == "\$HOME/.config/omarchy/plugins/tabanarchy" ]]; then
  [[ -z \${KILLED:-} ]] || { kill -"\$KILLED" "\$PPID"; exit 1; }
  case \${*: -2:1} in
    */.tabanarchy-install.*) [[ -z \${NO_PUBLISH:-} ]] || exit 1 ;;
    *) [[ -z \${NO_RESTORE:-} ]] || exit 1 ;;
  esac
fi
exec "$real_mv" "\$@"
FAKE
chmod +x "$work"/bin/*
export PATH="$work/bin:$PATH"

failures=0
fresh() {
  rm -rf "$HOME"
  mkdir -p "$plugins"
  echo '{"plugins":[{"id":"tabanarchy"}]}' >"$HOME/.config/omarchy/shell.json"
}
installed() {   # installed <id>: a plugin folder that install-local didn't make
  mkdir -p "$dest/.git"
  echo "{\"id\":\"$1\"}" >"$dest/manifest.json"
  echo mine >"$dest/mine"
}
check() {   # check <name> <command...>
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
run() { bash "$installer" "$@" >/dev/null 2>&1; }
fails() { ! "$@"; }
current() { cmp -s "$dest/manifest.json" "$root/manifest.json" && cmp -s "$dest/Tabanarchy.qml" "$root/Tabanarchy.qml"; }
untouched() { [[ $(cat "$dest/mine") == mine && -d $dest/.git ]]; }
kept() { [[ $(find "$plugins" -maxdepth 1 -name '.tabanarchy.bak.*' | wc -l) == "$1" ]]; }
tidy() { [[ -z $(find "$HOME/.config/omarchy" -maxdepth 1 -name '.tabanarchy-install.*') ]]; }
safe() { [[ $(cat "$plugins"/.tabanarchy.bak.*/mine) == mine ]]; }
our_hook() { cmp -s "$hook" "$root/tools/tabanarchy-update-check"; }
other_hook() { mkdir -p "$(dirname "$hook")" && printf '#!/bin/bash\necho other\n' >"$hook"; }
hook_is_other() { grep -qx 'echo other' "$hook"; }

fresh
check "installs" run
check "the files are there" current
check "but not the project's own" test ! -e "$dest/tools"
check "and the hook" our_hook
check "installs again over its own copy" run
check "which isn't kept" kept 0
check "nothing is left behind" tidy
check "removes" run --remove
check "the plugin is gone" test ! -e "$dest"
check "and the hook" test ! -e "$hook"

fresh
installed tabanarchy
INVALID=1 check "a copy that doesn't validate stops it" fails run
check "and what was installed is untouched" untouched
check "and there is no hook" test ! -e "$hook"
check "and nothing is left behind" tidy
check "a copy from GitHub is replaced" run
check "by the new one" current
check "and kept" kept 1

fresh
installed tabanarchy
NO_PUBLISH=1 check "a new copy that can't be put in place stops it" fails run
check "and the old one is back" untouched
check "with no second copy" kept 0
NO_PUBLISH=1 NO_RESTORE=1 check "nor can the old one be put back" fails run
check "but it is safe" safe
for signal in TERM KILL; do
  fresh
  installed tabanarchy
  KILLED=$signal check "stopped by SIG$signal between the moves" fails run
  check "the old copy is safe" safe
done
fresh
check "installs its own copy" run
touch "$dest/mine-too"
NO_PUBLISH=1 NO_RESTORE=1 check "its own old copy, neither move working" fails run
check "is safe as well" test -e "$(echo "$plugins"/.tabanarchy.bak.*/mine-too)"

fresh
installed someone.else
check "another plugin in that folder stops it" fails run
check "and is untouched" untouched
check "and isn't removed either" fails run --remove
check "still untouched" untouched

fresh
mkdir "$work/elsewhere"
ln -s "$work/elsewhere" "$dest"
check "a link stops it" fails run
check "and stays" test -L "$dest"

fresh
other_hook
check "another hook of that name doesn't stop it" run
check "and is left alone" hook_is_other
check "removing works too" run --remove
check "and still leaves it alone" hook_is_other
mkdir -p "$dest" && echo '{"id":"tabanarchy"}' >"$dest/manifest.json"
printf 'untouched\n' >"$work/linked"
ln -sf "$work/linked" "$hook"
check "a linked hook doesn't stop it" run
check "and isn't written through" test "$(cat "$work/linked")" = untouched

if ((failures)); then echo "$failures failed"; else echo "all passed"; fi
exit $((failures > 0))

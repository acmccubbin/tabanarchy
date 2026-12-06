#!/bin/bash
# Check that Tabarchy still works after an Omarchy update, and say so only if
# it doesn't. tools/install-local.sh installs this as an Omarchy post-update
# hook (~/.config/omarchy/hooks/post-update.d/tabarchy-check.hook); it can also
# be run by hand at any time:
#   tools/check-after-update.sh          report problems (desktop notification + stdout)
#   tools/check-after-update.sh --quiet  the same, without the "all good" line
#
# It never fails the update: every outcome exits 0.
#
# What it checks:
#   1. The plugin is installed, valid, and enabled in shell.json.
#   2. The running shell has it loaded, with the icon library it relies on.
#   3. Hyprland has its key bindings (the dofile line in bindings.lua loaded).
#   4. The few dock functions AppMatch.js copies from Omarchy (app matching and
#      icon lookup) are still the same as Omarchy's own. If Omarchy changed
#      them, Tabarchy keeps working but may match apps or icons differently
#      from the dock until AppMatch.js is updated.

quiet=false
[[ ${1:-} == "--quiet" ]] && quiet=true

plugin="$HOME/.config/omarchy/plugins/tabarchy"
config="$HOME/.config/omarchy/shell.json"
# TABARCHY_OMARCHY_PATH points only these file checks elsewhere (for testing).
omarchy_path="${TABARCHY_OMARCHY_PATH:-${OMARCHY_PATH:-/usr/share/omarchy}}"
dock_model="$omarchy_path/shell/plugins/dock/DockModel.js"
app_library="$omarchy_path/shell/services/AppLibrary.qml"

problems=()

if [[ ! -f $plugin/manifest.json ]]; then
  problems+=("The plugin is not installed at $plugin.")
else
  omarchy plugin validate "$plugin" >/dev/null 2>&1 || problems+=("omarchy plugin validate rejects the plugin.")
  jq -e '.plugins // [] | map(select(.id == "tabarchy")) | length > 0' "$config" >/dev/null 2>&1 ||
    problems+=("The plugin is not enabled in shell.json.")
fi

# The update restarts the shell shortly before post-update hooks run; give it
# time to come back.
status=""
for _ in $(seq 1 30); do
  status=$(omarchy-shell tabarchy status 2>/dev/null) && [[ $status == "{"* ]] && break
  status=""
  sleep 1
done
if [[ -z $status ]]; then
  problems+=("The shell is not running it (omarchy-shell tabarchy status gets no answer).")
elif ! jq -e '.appLibrary == true' <<<"$status" >/dev/null 2>&1; then
  problems+=("The shell no longer gives it the icon library, so icons may be missing.")
fi

if command -v hyprctl >/dev/null && hyprctl version >/dev/null 2>&1; then
  hyprctl binds -j 2>/dev/null | jq -e 'map(select(.description == "Tabarchy: next app")) | length > 0' >/dev/null 2>&1 ||
    problems+=("Hyprland has no Tabarchy key bindings: Super+Tab is back to Omarchy's default. Check the dofile line in ~/.config/hypr/bindings.lua and hyprctl configerrors.")
fi

if [[ ! -f $dock_model ]]; then
  problems+=("Omarchy's dock code moved ($dock_model is gone); AppMatch.js may be out of date.")
elif command -v node >/dev/null && [[ -f $plugin/AppMatch.js ]]; then
  changed=$(node - "$dock_model" "$plugin/AppMatch.js" <<'EOF' 2>&1
const vm = require("vm"), fs = require("fs")
const load = file => {
  const context = { module: { exports: {} } }
  vm.createContext(context)
  vm.runInContext(fs.readFileSync(file, "utf8").replace(/^\.pragma library\s*$/m, ""), context)
  return context
}
const dock = load(process.argv[2]), copy = load(process.argv[3])
const names = ["isMinimizedWorkspace", "claimingEntryId", "webAppEntryId", "iconCandidates"]
const changed = names.filter(n => typeof dock[n] !== "function" || String(dock[n]) !== String(copy[n]))
// The constants those functions read (the minimized workspace's name, ...).
for (const n of Object.keys(copy)) {
  if (n === "module" || typeof copy[n] === "function") continue
  if (JSON.stringify(dock[n]) !== JSON.stringify(copy[n])) changed.push(n)
}
console.log(changed.join(" "))
EOF
)
  [[ -n $changed ]] && problems+=("Omarchy changed dock code Tabarchy copies ($changed): apps or icons may not match the dock until AppMatch.js is updated.")
fi

if [[ -f $app_library ]] && ! grep -q 'function iconSource' "$app_library"; then
  problems+=("Omarchy's AppLibrary has no iconSource any more, which Tabarchy uses for icons.")
fi

if (( ${#problems[@]} == 0 )); then
  $quiet || echo "Tabarchy: all good."
  exit 0
fi

echo "Tabarchy needs a look after this update:"
printf '  - %s\n' "${problems[@]}"
body=$(printf '%s\n' "${problems[@]}")
if command -v omarchy-notification-send >/dev/null; then
  omarchy-notification-send -u critical "Tabarchy needs a look after the update" "$body" >/dev/null 2>&1 || true
elif command -v notify-send >/dev/null; then
  notify-send -u critical "Tabarchy needs a look after the update" "$body" || true
fi
exit 0

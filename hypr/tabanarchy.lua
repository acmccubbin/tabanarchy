-- Tabanarchy key bindings for Omarchy's Lua Hyprland config.
--
-- Load this from ~/.config/hypr/bindings.lua, after Omarchy's own bindings.
-- The check keeps Hyprland's config loading if the plugin is ever removed:
--
--   local tabanarchy = os.getenv("HOME") .. "/.config/omarchy/plugins/tabanarchy/hypr/tabanarchy.lua"
--   local present = io.open(tabanarchy)
--   if present then present:close() dofile(tabanarchy) end
--
-- What it changes, and nothing else:
--
--   Super + Tab / Super + Shift + Tab   switch apps (Omarchy: next/previous workspace)
--   Alt + Tab   / Alt + Shift + Tab     switch windows on this workspace (Omarchy: cycle windows)
--
-- While Super + Tab's strip is open, and only then, a Hyprland submap gives the
-- strip Super + ` (previous app, as on macOS), Super + arrows, Super + click and
-- Super + scroll. Every other binding, Omarchy's or yours, is left alone: the
-- submap shadows them for the length of a switch and they are back the moment
-- Super is let go.
--
-- Options, set before the loader lines:
--
--   TABANARCHY = { alt_tab = false }    leave Alt + Tab as Omarchy has it
--
-- Letting go of the modifier switches. Everything reaches the plugin through
-- Hyprland's global dispatcher (no process per key press, delivered in order).

local options = rawget(_G, "TABANARCHY")
if type(options) ~= "table" then
  options = {}
end
local take_alt_tab = options.alt_tab ~= false

local SUBMAP = "tabanarchy"

local function shortcut(name)
  return hl.dsp.global("tabanarchy:" .. name)
end

local MODIFIER_KEYS = { all = { "Super_L", "Super_R" }, workspace = { "Alt_L", "Alt_R" } }
local TAB_KEYS = { "Tab", "ISO_Left_Tab" }

local function any_down(keys)
  for _, key in ipairs(keys) do
    if hl.is_key_down(key) then
      return true
    end
  end
  return false
end

-- Whether hl.is_key_down has been seen to work here: it must report the
-- modifier as down while its Tab bind fires. Until it has, nothing relies on
-- it, and the plugin's own key handler and the release binds below catch the
-- modifier being let go instead (and the submap is never entered).
local key_state_works = false

local function leave_submap()
  if hl.get_current_submap() == SUBMAP then
    hl.dispatch(hl.dsp.submap("reset"))
  end
end

-- A config reload in the middle of a switch must not leave the keyboard in the
-- submap with nothing watching to bring it back.
leave_submap()

-- While a switch is in progress, watch the modifier and switch the moment it is
-- let go, however short the tap. Hyprland skips a release bind on a modifier
-- once another key was pressed during the hold, and the strip only has the
-- keyboard once it is mapped, so neither sees every quick tap; this does. The
-- timer runs only during a switch.
local watching = nil
local watcher
watcher = hl.timer(function()
  if not watching then
    watcher:set_enabled(false)
    leave_submap()
  elseif not any_down(MODIFIER_KEYS[watching]) then
    local mode = watching
    watching = nil
    watcher:set_enabled(false)
    leave_submap()
    hl.dispatch(shortcut("commit-" .. mode))
  end
end, { timeout = 10, type = "repeat" })
watcher:set_enabled(false)

-- A Lua function bind runs when its key goes down and again when it comes up,
-- with nothing to tell the two apart, so it asks whether Tab is down.
local function switch(mode, name)
  return function()
    local tab_down = any_down(TAB_KEYS)
    local modifier_down = any_down(MODIFIER_KEYS[mode])
    if tab_down or modifier_down then
      key_state_works = true
    end
    if key_state_works and not tab_down then
      return
    end
    hl.dispatch(shortcut(name))
    if key_state_works and modifier_down then
      watching = mode
      watcher:set_enabled(true)
      if mode == "all" and hl.get_current_submap() ~= SUBMAP then
        hl.dispatch(hl.dsp.submap(SUBMAP))
      end
    end
  end
end

local function rebind(keys, description, handler)
  hl.unbind(keys)
  hl.bind(keys, handler, { description = description })
end

rebind("SUPER + TAB", "Tabanarchy: next app", switch("all", "next-all"))
rebind("SUPER + SHIFT + TAB", "Tabanarchy: previous app", switch("all", "prev-all"))
if take_alt_tab then
  rebind("ALT + TAB", "Tabanarchy: next window on this workspace", switch("workspace", "next-workspace"))
  rebind("ALT + SHIFT + TAB", "Tabanarchy: previous window on this workspace", switch("workspace", "prev-workspace"))
end

-- The keys the open strip takes while Super is held. Unbound keys (Escape,
-- Return) go on to the strip, which has the keyboard.
hl.define_submap(SUBMAP, function()
  local function bind(keys, name, description)
    hl.bind(keys, shortcut(name), { description = "Tabanarchy: " .. description })
  end
  hl.bind("SUPER + TAB", switch("all", "next-all"), { description = "Tabanarchy: next app" })
  hl.bind("SUPER + SHIFT + TAB", switch("all", "prev-all"), { description = "Tabanarchy: previous app" })
  bind("SUPER + code:49", "prev-all", "previous app")
  bind("SUPER + LEFT", "left", "previous window or app")
  bind("SUPER + RIGHT", "right", "next window or app")
  bind("SUPER + DOWN", "expand", "down into the app's windows")
  bind("SUPER + UP", "collapse", "back up to the apps")
  bind("SUPER + mouse:272", "click", "click the strip")
  bind("SUPER + mouse_down", "next-all", "scroll the strip")
  bind("SUPER + mouse_up", "prev-all", "scroll the strip")
end)

-- Fallback for a Hyprland whose hl.is_key_down doesn't see the keyboard: a press
-- bind on the modifier and a release bind that is transparent, non-consuming
-- and modifier-blind, as in Omarchy's o.bind_hold (helpers.lua). The key still
-- reaches the focused app. The plugin ignores a release unless that strip is
-- open, so a second report of the same release does nothing.
local pass_through = { transparent = true, ignore_mods = true, non_consuming = true }
local release_keys = { all = { "SUPER + Super_L", "SUPER + Super_R" } }
if take_alt_tab then
  release_keys.workspace = { "ALT + Alt_L" }
end

for mode, keys in pairs(release_keys) do
  local commit = shortcut("commit-" .. mode)
  for _, key in ipairs(keys) do
    hl.bind(key, function() end, pass_through)
    local release = { release = true, description = "Tabanarchy: switch on release" }
    for option, value in pairs(pass_through) do
      release[option] = value
    end
    hl.bind(key, function()
      if not watching then
        hl.dispatch(commit)
      end
    end, release)
  end
end

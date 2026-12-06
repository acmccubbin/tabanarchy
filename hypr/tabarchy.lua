-- Tabarchy key bindings for Omarchy's Lua Hyprland config.
--
-- Load this from ~/.config/hypr/bindings.lua:
--   dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/tabarchy/hypr/tabarchy.lua")
--
-- Super + Tab / Super + Shift + Tab    switch apps (replaces next/previous workspace)
-- Alt + Tab   / Alt + Shift + Tab      switch windows on this workspace (replaces cycle window)
-- Super + `                            while switching: apps or windows; otherwise the Quake console
--
-- Letting go of the modifier switches. Everything reaches the plugin through
-- Hyprland's global dispatcher (no process per key press, delivered in order).

local function shortcut(name)
  return hl.dsp.global("tabarchy:" .. name)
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
-- modifier being let go instead.
local key_state_works = false

-- Super + mouse and Super + arrows belong to Hyprland (drag a window, scroll
-- workspaces, move focus), so with Super held they would never reach the strip.
-- While a Super + Tab switch is in progress these binds hand them to the strip
-- instead (click switches, scroll moves along the apps, Down steps into the
-- selected app's row of windows and Left/Right move along it, Up goes back), the way Omarchy's slurp picker
-- borrows Tab (bindings/utilities.lua). They are re-made here with handles so
-- each pair can be flipped; descriptions and actions match Omarchy's own
-- (bindings/tiling.lua).
local function alive(keybind)
  return keybind ~= nil and tostring(keybind) ~= "HL.Keybind(expired)"
end

local borrowed = {}
local function borrow(keys, normal, normal_options, during, description)
  hl.unbind(keys)
  local pair = {
    normal = hl.bind(keys, normal, normal_options),
    during = hl.bind(keys, during, { description = description }),
  }
  if alive(pair.during) then
    pair.during:set_enabled(false)
  end
  table.insert(borrowed, pair)
end

borrow("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Move window" },
  shortcut("click"), "Tabarchy: click the strip while switching")
borrow("SUPER + mouse_down", hl.dsp.focus({ workspace = "m+1" }), { description = "Scroll active workspace forward" },
  shortcut("next-all"), "Tabarchy: scroll the strip while switching")
borrow("SUPER + mouse_up", hl.dsp.focus({ workspace = "m-1" }), { description = "Scroll active workspace backward" },
  shortcut("prev-all"), "Tabarchy: scroll the strip while switching")
borrow("SUPER + LEFT", hl.dsp.focus({ direction = "l" }), { description = "Focus on left window" },
  shortcut("left"), "Tabarchy: previous window or app while switching")
borrow("SUPER + RIGHT", hl.dsp.focus({ direction = "r" }), { description = "Focus on right window" },
  shortcut("right"), "Tabarchy: next window or app while switching")
borrow("SUPER + UP", hl.dsp.focus({ direction = "u" }), { description = "Focus on above window" },
  shortcut("collapse"), "Tabarchy: back up to the apps while switching")
borrow("SUPER + DOWN", hl.dsp.focus({ direction = "d" }), { description = "Focus on below window" },
  shortcut("expand"), "Tabarchy: down into an app's windows while switching")

local function lend(on)
  for _, pair in ipairs(borrowed) do
    if alive(pair.normal) and alive(pair.during) then
      pair.normal:set_enabled(not on)
      pair.during:set_enabled(on)
    end
  end
end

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
    lend(false)
  elseif not any_down(MODIFIER_KEYS[watching]) then
    local mode = watching
    watching = nil
    watcher:set_enabled(false)
    lend(false)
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
      if mode == "all" then
        lend(true)
      end
    end
  end
end

local function rebind(keys, description, handler)
  hl.unbind(keys)
  hl.bind(keys, handler, { description = description })
end

rebind("SUPER + TAB", "Tabarchy: next app", switch("all", "next-all"))
rebind("SUPER + SHIFT + TAB", "Tabarchy: previous app", switch("all", "prev-all"))
rebind("ALT + TAB", "Tabarchy: next window on this workspace", switch("workspace", "next-workspace"))
rebind("ALT + SHIFT + TAB", "Tabarchy: previous window on this workspace", switch("workspace", "prev-workspace"))

-- Super + ` : the plugin regroups the strip if it is open, and otherwise opens
-- the Quake console as Omarchy's own binding does.
rebind("SUPER + code:49", "Toggle Quake console (Tabarchy: apps or windows while switching)", shortcut("grave"))

-- Fallback for a Hyprland whose hl.is_key_down doesn't see the keyboard: a press
-- bind on the modifier and a release bind that is transparent, non-consuming
-- and modifier-blind, as in Omarchy's o.bind_hold (helpers.lua). The key still
-- reaches the focused app. The plugin ignores a release unless that strip is
-- open, so a second report of the same release does nothing.
local pass_through = { transparent = true, ignore_mods = true, non_consuming = true }

for mode, keys in pairs({ all = { "SUPER + Super_L", "SUPER + Super_R" }, workspace = { "ALT + Alt_L" } }) do
  local commit = shortcut("commit-" .. mode)
  for _, key in ipairs(keys) do
    hl.bind(key, function() end, pass_through)
    local release = { release = true, description = "Tabarchy: switch on release" }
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

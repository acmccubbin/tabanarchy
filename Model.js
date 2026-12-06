.pragma library

// Tabanarchy's switching logic, kept free of QML so it can be tested with node.
//
// A window here is a plain object:
//   { address, appId, key, title, workspaceId, workspaceName, monitorName,
//     minimized, dialog, recency }
// key is the app it belongs to (its desktop entry id, else its app id), and
// recency is its place in the focus history (0 = most recent, -1 = unknown).

var GROUPINGS = ["app", "window"]
var SCOPES = ["all", "monitor", "workspace"]

function normalizeGrouping(value, fallback) {
  var v = String(value || "")
  return GROUPINGS.indexOf(v) >= 0 ? v : (fallback || "app")
}

function normalizeScope(value, fallback) {
  var v = String(value || "")
  return SCOPES.indexOf(v) >= 0 ? v : (fallback || "all")
}

// The settings for one way of opening the switcher. "all" is Command-Tab,
// "workspace" is Option-Tab. Each reads its own keys from the plugin's entry in
// shell.json, then falls back to the defaults below.
//   { "id": "tabanarchy", "grouping": "app", "scope": "all",
//     "workspaceGrouping": "window", "workspaceScope": "workspace" }
function settingsFor(mode, config) {
  var c = config || {}
  if (mode === "workspace") {
    return {
      grouping: normalizeGrouping(c.workspaceGrouping, "window"),
      scope: normalizeScope(c.workspaceScope, "workspace")
    }
  }
  return {
    grouping: normalizeGrouping(c.grouping, "app"),
    scope: normalizeScope(c.scope, "all")
  }
}

// Unknown recency sorts after every known one, oldest address last, so the
// order is stable between calls.
function recencyRank(window) {
  var r = Number(window.recency)
  return isFinite(r) && r >= 0 ? r : 1e9
}

function compareRecency(a, b) {
  var d = recencyRank(a) - recencyRank(b)
  if (d !== 0) return d
  return String(a.address) < String(b.address) ? -1 : String(a.address) > String(b.address) ? 1 : 0
}

// Which windows the switcher offers. Special workspaces (the scratchpad, the
// Quake console) are left out, except Omarchy's minimized one: Command-Tab is a
// way back to a minimized window, as on macOS. Dialogs go with their parent.
function inScope(window, scope, here) {
  if (!window || !window.address) return false
  if (window.dialog && !window.minimized) return false
  if (!window.minimized && !(window.workspaceId >= 1)) return false
  if (scope === "workspace") return !window.minimized && window.workspaceId === here.workspaceId
  if (scope === "monitor") return !window.minimized && window.monitorName === here.monitorName
  return true
}

// Entries the strip shows, most recently used first. One per app ("app") with
// all of its windows in recency order, or one per window ("window").
//   here = { workspaceId, monitorName }
function buildEntries(windows, grouping, scope, here) {
  var list = (windows || []).filter(function(w) { return inScope(w, scope, here || {}) })
  list.sort(compareRecency)
  if (grouping === "window") {
    return list.map(function(w) {
      return { key: w.key, windows: [w], title: w.title || "" }
    })
  }
  var byKey = {}
  var out = []
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    var k = String(w.key || w.appId || w.address)
    if (!byKey[k]) {
      byKey[k] = { key: k, windows: [], title: "" }
      out.push(byKey[k])
    }
    byKey[k].windows.push(w)
  }
  return out
}

// Where the selection starts. macOS starts on the second app, the one used
// before this one, so a single Command-Tab goes back to it. The first entry is
// the one in use only when it holds the focused window.
function initialIndex(entries, activeAddress, step) {
  var n = entries.length
  if (n === 0) return -1
  var firstIsActive = !!activeAddress && entries[0].windows.some(function(w) { return w.address === activeAddress })
  if (step < 0) return n - 1
  if (n === 1) return 0
  return firstIsActive ? 1 : 0
}

function wrap(index, step, n) {
  if (n <= 0) return -1
  return ((index + step) % n + n) % n
}

// After a grouping switch, keep the selection on the same window or app.
function indexAfterRegroup(entries, previous) {
  if (!previous || entries.length === 0) return entries.length ? 0 : -1
  var address = previous.windows && previous.windows[0] ? previous.windows[0].address : ""
  for (var i = 0; i < entries.length; i++) {
    for (var j = 0; j < entries[i].windows.length; j++) {
      if (entries[i].windows[j].address === address) return i
    }
  }
  for (var k = 0; k < entries.length; k++) if (entries[k].key === previous.key) return k
  return 0
}

// An app's windows as entries of their own, most recent first, for opening an
// app in the strip (Down) to pick one of its windows, as macOS does. The
// selection starts on the most recent window that isn't the focused one, so a
// second app window is one key away.
function windowEntries(item, activeAddress) {
  var windows = item && item.windows ? item.windows.slice() : []
  windows.sort(compareRecency)
  var entries = windows.map(function(w) { return { key: w.key, windows: [w], title: w.title || "" } })
  var start = entries.length > 1 && entries[0].windows[0].address === activeAddress ? 1 : 0
  return { entries: entries, index: entries.length ? start : -1 }
}

// The row of windows under a multi-window app. -1 is the app itself (letting
// go switches to its most recent window). Down enters the row at start and
// stays there; Up goes back to the app.
function windowStep(current, direction, count, start) {
  if (count <= 0) return -1
  if (direction < 0) return -1
  return current >= 0 ? Math.min(current, count - 1) : Math.max(0, Math.min(start, count - 1))
}

// The focus history, most recent first, as window addresses. Hyprland's own
// focusHistoryID (0 = focused) seeds it at startup.
function seedHistory(clients) {
  return (clients || [])
    .filter(function(c) { return c && c.address && isFinite(Number(c.focusHistoryID)) })
    .sort(function(a, b) { return Number(a.focusHistoryID) - Number(b.focusHistoryID) })
    .map(function(c) { return normalizeAddress(c.address) })
}

function touchHistory(history, address, limit) {
  var a = normalizeAddress(address)
  if (!a) return history
  var next = (history || []).filter(function(x) { return x !== a })
  next.unshift(a)
  if (next.length > (limit || 300)) next.length = limit || 300
  return next
}

function normalizeAddress(value) {
  var a = String(value || "").trim().toLowerCase()
  if (!a) return ""
  if (a.indexOf("0x") !== 0) a = "0x" + a
  return /^0x[0-9a-f]+$/.test(a) ? a : ""
}

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "AppMatch.js" as AppMatch

// Tabanarchy: a macOS-style app switcher for the Omarchy shell.
//
// Hold Super and tap Tab: a strip of running apps opens in the middle of the
// screen, most recently used first, with the one used before this one
// selected. Tab and Shift+Tab move along it, and letting go of Super switches.
// Alt+Tab is the same strip limited to the windows on the current workspace.
//
// The key bindings live in hypr/tabanarchy.lua and drive this service over
// `omarchy-shell tabanarchy <method>`. The modifier's release reaches it from
// Hyprland too, so a quick tap that lets go before the strip opens still
// switches.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string pluginId: "tabanarchy"

  // The version of the code that is running. It is written here rather than read
  // from manifest.json because an update replaces the files while the shell goes
  // on running the old code until it restarts. tests/model.test.js checks that
  // the two agree.
  readonly property string version: "0.4.1"

  // The version of the files on disk: a different one runs from the next login.
  property string installedVersion: ""
  FileView {
    id: installedManifest
    path: String(Qt.resolvedUrl("manifest.json")).replace(/^file:\/\//, "")
    printErrors: false
    onLoaded: {
      var parsed = root.parseConfig(text())
      root.installedVersion = parsed && typeof parsed.version === "string" ? parsed.version : ""
    }
    onLoadFailed: root.installedVersion = ""
  }

  // Debug log to the shell journal while $XDG_RUNTIME_DIR/tabanarchy-debug
  // exists: journalctl --user -t omarchy-shell | grep tabanarchy-dbg
  property bool debug: false
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/tabanarchy-debug"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.debug = true
    onLoadFailed: root.debug = false
  }
  function dbg(message) {
    if (root.debug) console.log("tabanarchy-dbg " + message + " t=" + Date.now())
  }
  readonly property var appLibrary: shell ? shell.appLibrary : null

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Settings: this plugin's entry in shell.json's plugins[] ----------

  property var userConfig: ({})
  readonly property var pluginConfig: {
    var list = root.userConfig && Array.isArray(root.userConfig.plugins) ? root.userConfig.plugins : []
    for (var i = 0; i < list.length; i++) {
      var entry = list[i]
      if (entry && typeof entry === "object" && entry.id === root.pluginId) return entry
    }
    return ({})
  }

  function parseConfig(text) {
    try {
      var parsed = JSON.parse(String(text || ""))
      return parsed && typeof parsed === "object" ? parsed : null
    } catch (e) {
      return null
    }
  }

  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    onFileChanged: reload()
    // A half-written file fails to parse; keep the last good config.
    onLoaded: {
      var parsed = root.parseConfig(text())
      if (parsed) root.userConfig = parsed
    }
  }

  // ---- Focus history, most recent first, as window addresses ------------

  property var history: []

  Process {
    id: seedHistory
    command: ["hyprctl", "clients", "-j"]
    running: true
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var clients = root.parseConfig(text)
        if (!Array.isArray(clients)) return
        // Anything focused while this ran stays in front.
        var seeded = Model.seedHistory(clients)
        var merged = root.history.slice()
        for (var i = 0; i < seeded.length; i++) if (merged.indexOf(seeded[i]) < 0) merged.push(seeded[i])
        root.history = merged
      }
    }
  }

  function addressOfWayland(toplevel) {
    if (!toplevel) return ""
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].wayland === toplevel) return Model.normalizeAddress(values[i].address)
    }
    return ""
  }

  readonly property string activeAddress: addressOfWayland(ToplevelManager.activeToplevel)
  onActiveAddressChanged: if (activeAddress) history = Model.touchHistory(history, activeAddress)

  // ---- Apps: the same desktop entry and icon a window gets in the dock ---

  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = AppMatch.claimingEntryId(appId, root.terminalEntries) || AppMatch.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  function iconFor(item) {
    if (!item || !item.windows.length) return ""
    var first = item.windows[0]
    var candidates = AppMatch.iconCandidates(first.entry ? first.entry.icon : "", item.key)
    if (root.appLibrary) {
      var resolved = root.appLibrary.iconSource(candidates)
      if (resolved) return resolved
    }
    for (var i = 0; i < candidates.length; i++) {
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameFor(item) {
    if (!item || !item.windows.length) return ""
    var first = item.windows[0]
    return first.entry && first.entry.name ? first.entry.name : first.appId
  }

  // Every window Hyprland knows, in the shape Model.js works with.
  function snapshot() {
    var out = []
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      var t = values[i]
      var w = t.wayland
      if (!w || !w.appId) continue
      var address = Model.normalizeAddress(t.address)
      if (!address) continue
      var workspace = t.workspace
      var entry = root.entryForAppId(w.appId)
      out.push({
        address: address,
        appId: w.appId,
        key: entry ? entry.id : w.appId,
        entry: entry,
        title: w.title || t.title || "",
        workspaceId: workspace ? workspace.id : -1,
        workspaceName: workspace ? workspace.name : "",
        monitorName: t.monitor ? t.monitor.name : "",
        minimized: !!workspace && AppMatch.isMinimizedWorkspace(workspace.name),
        dialog: !!w.parent,
        recency: root.history.indexOf(address),
        toplevel: t
      })
    }
    return out
  }

  function here() {
    var monitor = Hyprland.focusedMonitor
    return {
      workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1,
      monitorName: monitor ? monitor.name : ""
    }
  }

  // ---- The lock screen ----------------------------------------------------
  //
  // Hyprland runs none of the key bindings while the session is locked, but
  // omarchy-shell calls still get here. So nothing is shown, previewed or
  // switched to without the lock service saying the session is unlocked. It has
  // no signal a service plugin can follow, so it is asked on opening, four times
  // a second while open, and once more before switching. An answer holds for
  // 750 ms: a late or failed one closes the strip.

  property bool unlocked: false
  // Counts the strips opened, so an answer meant for an earlier one is ignored.
  property int session: 0

  function askLock() {
    if (lockCheck.running) return   // its answer is on the way
    lockCheck.session = root.session
    lockCheck.running = true
  }

  function lockAnswered(session, text) {
    root.dbg("lock answer '" + text + "' for " + session + " of " + root.session + " opened=" + root.opened)
    if (!root.opened) return
    if (session !== root.session) {
      Qt.callLater(root.askLock)
      return
    }
    if (text !== "false") {
      if (text !== "true") console.warn("tabanarchy: no answer from the lock service, not opening")
      root.close()
      return
    }
    root.unlocked = true
    lockLease.restart()
    if (root.pendingWindow) {
      var window = root.pendingWindow
      root.close()
      root.bringForward(window)
    } else if (root.revealWanted) {
      root.reveal()
    }
  }

  Process {
    id: lockCheck
    property int session: 0
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.lockAnswered(lockCheck.session, String(text).trim())
    }
  }
  Timer {
    interval: 250
    repeat: true
    running: root.opened
    onTriggered: root.askLock()
  }
  Timer {
    id: lockLease
    interval: 750
    onTriggered: root.close()
  }

  // ---- Switching ---------------------------------------------------------

  property bool opened: false
  // The strip is on screen. Only reveal() sets it, and only once unlocked.
  property bool revealed: false
  property bool revealWanted: false
  // The window let go on, until the lock service has answered.
  property var pendingWindow: null
  property string mode: "all"         // "all" (Super+Tab) or "workspace" (Alt+Tab)
  property string grouping: "app"
  property string scope: "all"
  property var windowsSnapshot: []
  property var entries: []
  property int selectedIndex: -1
  readonly property var selectedEntry: selectedIndex >= 0 && selectedIndex < entries.length ? entries[selectedIndex] : null

  readonly property bool showingWindows: root.grouping === "window"

  // The window list that pops up under a selected app with more than one
  // window, newest first. windowIndex is the row picked in it, or -1 for the
  // app itself (letting go then switches to its most recent window).
  readonly property var listedWindows: {
    var item = root.selectedEntry
    if (root.grouping !== "app" || !item || item.windows.length < 2) return []
    return Model.windowEntries(item, root.activeAddress).entries.map(function(e) { return e.windows[0] })
  }
  property int windowIndex: -1
  onSelectedIndexChanged: root.windowIndex = -1
  readonly property var selectedWindow: {
    if (root.windowIndex >= 0 && root.windowIndex < root.listedWindows.length) return root.listedWindows[root.windowIndex]
    var item = root.selectedEntry
    return item && item.windows.length ? item.windows[0] : null
  }

  // The selected tile's outline and fill: the theme's accent, as Omarchy's
  // background picker marks its selection.
  readonly property color highlight: Commons.Color.accent

  function reveal() {
    revealTimer.stop()
    root.revealWanted = !root.unlocked
    root.revealed = root.unlocked
  }

  function rebuild(keepSelection) {
    var previous = keepSelection ? root.selectedEntry : null
    root.entries = Model.buildEntries(root.windowsSnapshot, root.grouping, root.scope, root.here())
    if (keepSelection) root.selectedIndex = Model.indexAfterRegroup(root.entries, previous)
  }

  function step(requestedMode, direction) {
    root.dbg("step " + requestedMode + " " + direction + " opened=" + root.opened)
    if (root.pendingWindow) return   // already switching
    var m = requestedMode === "workspace" ? "workspace" : "all"
    if (root.opened && root.mode === m) {
      root.selectedIndex = Model.wrap(root.selectedIndex, direction, root.entries.length)
      // A second Tab means browsing, not a quick switch back: show the strip
      // now rather than at the end of the reveal delay.
      root.reveal()
      return
    }
    var settings = Model.settingsFor(m, root.pluginConfig)
    root.mode = m
    root.grouping = settings.grouping
    root.scope = settings.scope
    Hyprland.refreshToplevels()
    root.windowsSnapshot = root.snapshot()
    root.rebuild(false)
    if (root.entries.length === 0) {
      root.close()
      return
    }
    root.selectedIndex = Model.initialIndex(root.entries, root.activeAddress, direction)
    root.session++
    root.opened = true
    lockLease.restart()
    root.askLock()
    revealTimer.restart()
  }

  // Left and Right: along the window row while in it, otherwise along the apps.
  function across(direction) {
    if (!root.opened) return
    if (root.windowIndex >= 0 && root.listedWindows.length) {
      root.windowIndex = Model.wrap(root.windowIndex, direction, root.listedWindows.length)
      return
    }
    root.step(root.mode, direction)
  }

  // Down and Up move into and out of the window row (Model.windowStep).
  function moveInList(direction) {
    var count = root.listedWindows.length
    if (!root.opened || count === 0) return
    var start = Model.windowEntries(root.selectedEntry, root.activeAddress).index
    root.windowIndex = Model.windowStep(root.windowIndex, direction, count, start)
    root.reveal()
  }

  // ? (or / without Shift) shows the keys and the version above the strip.
  property bool helpShown: false
  function toggleHelp() {
    if (!root.opened) return
    root.helpShown = !root.helpShown
    if (root.helpShown) installedManifest.reload()
    root.reveal()
  }

  function toggleGrouping() {
    if (!root.opened) return
    root.grouping = root.grouping === "app" ? "window" : "app"
    root.rebuild(true)
  }

  // Letting go of the modifier switches, if the strip it opened is the one
  // open: every Super or Alt release reports here, and the key handler below
  // can report the same release again once the strip is closed.
  function commitFor(requestedMode) {
    root.dbg("commitFor " + requestedMode + " opened=" + root.opened + " mode=" + root.mode)
    if (root.opened && root.mode === requestedMode) root.commit()
  }

  function commit() {
    root.dbg("commit opened=" + root.opened + " index=" + root.selectedIndex)
    if (!root.opened || root.pendingWindow) return
    var window = root.selectedWindow
    if (!window) {
      root.close()
      return
    }
    // Off the screen at once; lockAnswered() switches, a few milliseconds later.
    revealTimer.stop()
    root.revealWanted = false
    root.revealed = false
    root.pendingWindow = window
    root.askLock()
  }

  function cancel() {
    root.close()
  }

  // The tile or window row under the pointer, or -1. A click with Super held
  // never reaches the strip (Hyprland's drag bind has it), so the bindings send
  // it here instead.
  property int hoveredIndex: -1
  property int hoveredRow: -1

  // Hover selects only when the mouse really moves. The strip, or a window list,
  // that appears under a resting pointer must not take the selection from the
  // keyboard: Qt reports the pointer there without it having moved.
  // When the strip appears, Qt can first report the pointer where it was when
  // the strip last closed and only then where it is, which looks like a move.
  // So hover is armed a moment after the strip shows, and then needs a move.
  property var lastPointer: null
  property bool hoverArmed: false
  onRevealedChanged: {
    root.hoverArmed = false
    if (root.revealed) hoverArm.restart()
    else hoverArm.stop()
  }
  Timer {
    id: hoverArm
    interval: 150
    onTriggered: root.hoverArmed = true
  }
  function pointerMoved(point) {
    var last = root.lastPointer
    root.lastPointer = { x: point.x, y: point.y }
    var moved = !!last && Math.abs(point.x - last.x) + Math.abs(point.y - last.y) >= 1
    root.dbg("pointer " + Math.round(point.x) + "," + Math.round(point.y) + " moved=" + moved + " armed=" + root.hoverArmed)
    return moved && root.hoverArmed
  }
  function pointerOnTile(index, point) {
    if (!root.pointerMoved(point)) return
    root.hoveredIndex = index
    root.hoveredRow = -1
    if (root.selectedIndex !== index) root.selectedIndex = index
    else root.windowIndex = -1
  }
  function pointerOnRow(row, point) {
    if (!root.pointerMoved(point)) return
    root.hoveredRow = row
    root.hoveredIndex = -1
    root.windowIndex = row
  }

  function click() {
    if (!root.opened) return
    if (!root.revealed) return
    if (root.hoveredRow >= 0 && root.hoveredRow < root.listedWindows.length) {
      root.windowIndex = root.hoveredRow
      root.commit()
    } else if (root.hoveredIndex >= 0 && root.hoveredIndex < root.entries.length) {
      root.selectedIndex = root.hoveredIndex
      root.commit()
    } else {
      root.cancel()
    }
  }

  function close() {
    revealTimer.stop()
    lockLease.stop()
    root.opened = false
    root.unlocked = false
    root.revealed = false
    root.revealWanted = false
    root.pendingWindow = null
    root.helpShown = false
    root.entries = []
    root.windowsSnapshot = []
    root.selectedIndex = -1
    root.hoveredIndex = -1
    root.hoveredRow = -1
    root.windowIndex = -1
    root.lastPointer = null
  }

  // As the dock does it: a minimized window first comes back to the workspace
  // in front of the user, then the window is focused (switching workspace if
  // it is on another one) and raised.
  function bringForward(window) {
    var address = Model.normalizeAddress(window.address)
    if (!address) {
      if (window.toplevel && window.toplevel.wayland) window.toplevel.wayland.activate()
      return
    }
    var target = "window = \"address:" + address + "\""
    if (window.minimized) {
      var ws = root.here().workspaceId
      if (!(ws >= 1)) return
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + ws + "\", " + target + " })")
    }
    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
  }

  // The strip waits a moment before it shows, so a quick Super+Tab back to the
  // last app doesn't flash it, as on macOS.
  // How long Super must be held before the strip shows (shell.json
  // "revealDelay", milliseconds, 0-2000).
  readonly property int revealDelay: {
    var value = Number(root.pluginConfig.revealDelay)
    return isFinite(value) && value >= 0 && value <= 2000 ? Math.round(value) : 250
  }

  Timer {
    id: revealTimer
    interval: root.revealDelay
    repeat: false
    onTriggered: if (root.opened) root.reveal()
  }

  // The key bindings (hypr/tabanarchy.lua) reach these through Hyprland's
  // global dispatcher, hl.dsp.global("tabanarchy:<name>"): no process per key
  // press, and the calls arrive in the order the keys were pressed.
  GlobalShortcut { appid: "tabanarchy"; name: "next-all"; description: "Tabanarchy: next app"; onPressed: root.step("all", 1) }
  GlobalShortcut { appid: "tabanarchy"; name: "prev-all"; description: "Tabanarchy: previous app"; onPressed: root.step("all", -1) }
  GlobalShortcut { appid: "tabanarchy"; name: "next-workspace"; description: "Tabanarchy: next window on this workspace"; onPressed: root.step("workspace", 1) }
  GlobalShortcut { appid: "tabanarchy"; name: "prev-workspace"; description: "Tabanarchy: previous window on this workspace"; onPressed: root.step("workspace", -1) }
  GlobalShortcut { appid: "tabanarchy"; name: "click"; description: "Tabanarchy: click while switching"; onPressed: root.click() }
  GlobalShortcut { appid: "tabanarchy"; name: "expand"; description: "Tabanarchy: down into the selected app's windows"; onPressed: root.moveInList(1) }
  GlobalShortcut { appid: "tabanarchy"; name: "collapse"; description: "Tabanarchy: back up to the apps"; onPressed: root.moveInList(-1) }
  GlobalShortcut { appid: "tabanarchy"; name: "left"; description: "Tabanarchy: previous window or app"; onPressed: root.across(-1) }
  GlobalShortcut { appid: "tabanarchy"; name: "right"; description: "Tabanarchy: next window or app"; onPressed: root.across(1) }
  // Bound to the modifier's release. Both signals are taken (the dispatch from
  // a release bind may arrive as either); the second finds the strip closed.
  GlobalShortcut { appid: "tabanarchy"; name: "commit-all"; description: "Tabanarchy: switch on Super release"; onPressed: root.commitFor("all"); onReleased: root.commitFor("all") }
  GlobalShortcut { appid: "tabanarchy"; name: "commit-workspace"; description: "Tabanarchy: switch on Alt release"; onPressed: root.commitFor("workspace"); onReleased: root.commitFor("workspace") }

  // The same over omarchy-shell, for scripts and testing:
  //   omarchy-shell tabanarchy next all | prev workspace | commit | status
  ShellIpc {
    target: "tabanarchy"

    function next(mode: string): void { root.step(mode, 1) }
    function prev(mode: string): void { root.step(mode, -1) }
    function commit(): void { root.commit() }
    function cancel(): void { root.cancel() }
    function toggleGrouping(): void { root.toggleGrouping() }
    function toggleHelp(): void { root.toggleHelp() }
    function expand(): void { root.moveInList(1) }
    function collapse(): void { root.moveInList(-1) }
    function left(): void { root.across(-1) }
    function right(): void { root.across(1) }
    function status(): string {
      return JSON.stringify({
        version: root.version,
        installedVersion: root.installedVersion,
        opened: root.opened,
        revealed: root.revealed,
        helpShown: root.helpShown,
        mode: root.mode,
        grouping: root.grouping,
        windowIndex: root.windowIndex,
        listedWindows: !root.unlocked ? [] : root.listedWindows.map(function(w) { return w.address }),
        scope: root.scope,
        selectedIndex: root.selectedIndex,
        entries: !root.unlocked ? [] : root.entries.map(function(e) {
          return { key: e.key, name: root.nameFor(e), windows: e.windows.map(function(w) { return w.address }) }
        }),
        history: root.history.length,
        appLibrary: !!root.appLibrary
      })
    }
  }

  // ---- The strip -----------------------------------------------------------

  OverlayWindow {
    id: overlay
    // Mapped as soon as a switch starts and the session is known to be unlocked
    // (a few milliseconds), so it holds the keyboard and sees the
    // modifier let go even on a quick tap; Hyprland's own release bind doesn't
    // fire after Tab was pressed during the hold. The strip itself stays
    // invisible until revealTimer, so a quick tap draws nothing.
    shown: root.opened && root.unlocked
    WlrLayershell.namespace: "tabanarchy"

    onShownChanged: if (shown) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    onContentRevealedChanged: if (contentRevealed) Qt.callLater(function() { keyCatcher.forceActiveFocus() })

    readonly property int tile: Style.space(104)
    readonly property int iconSize: Style.space(72)
    readonly property int pad: Style.space(14)

    // A click outside the strip closes it without switching.
    MouseArea {
      anchors.fill: parent
      enabled: root.revealed
      onClicked: root.cancel()
    }

    Item {
      id: keyCatcher
      focus: true
      Keys.onPressed: function(event) {
        var key = Util.readingKey(event)
        if (key === Qt.Key_Escape) root.cancel()
        else if (key === Qt.Key_Tab) root.step(root.mode, 1)
        else if (key === Qt.Key_Backtab || key === Qt.Key_QuoteLeft) root.step(root.mode, -1)
        else if (key === Qt.Key_Right) root.across(1)
        else if (key === Qt.Key_Left) root.across(-1)
        else if (key === Qt.Key_Down) root.moveInList(1)
        else if (key === Qt.Key_Up) root.moveInList(-1)
        else if (key === Qt.Key_Return || key === Qt.Key_Enter) root.commit()
        else if (key === Qt.Key_Question || key === Qt.Key_Slash) { if (!event.isAutoRepeat) root.toggleHelp() }
        else return
        event.accepted = true
      }
      Keys.onReleased: function(event) {
        var k = event.key
        root.dbg("key released " + k)
        if (k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_Meta) root.commitFor("all")
        else if (k === Qt.Key_Alt) root.commitFor("workspace")
      }
    }

    Rectangle {
      id: card
      visible: root.revealed
      anchors.centerIn: parent
      width: Math.min(strip.contentWidth + overlay.pad * 2, parent.width - Style.gapsOut * 4)
      height: overlay.tile + label.implicitHeight + overlay.pad * 2 + Style.spacing.sm
      radius: Math.max(Style.cornerRadius * 2, Style.space(18))
      color: Commons.Color.popups.background
      border.color: Commons.Color.popups.border
      border.width: Style.normalBorderWidth

      // Swallow clicks on the card itself.
      MouseArea { anchors.fill: parent }

      ListView {
        id: strip
        x: overlay.pad
        y: overlay.pad
        width: parent.width - overlay.pad * 2
        height: overlay.tile
        orientation: ListView.Horizontal
        interactive: false
        clip: true
        model: root.entries
        currentIndex: root.selectedIndex
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Item {
          id: tile
          required property var modelData
          required property int index
          readonly property bool selected: index === root.selectedIndex
          width: overlay.tile
          height: overlay.tile

          // The selection: a solid outline in the accent over a tint of it, so
          // it reads at a glance over any wallpaper. No animation: it moves
          // with every key press.
          Rectangle {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            radius: Math.max(Style.cornerRadius * 1.5, Style.space(14))
            // While a window row under it is picked, the app keeps only its
            // outline: the row is where the selection is, the app is its parent.
            color: tile.selected && root.windowIndex < 0 ? Qt.rgba(root.highlight.r, root.highlight.g, root.highlight.b, 0.22) : "transparent"
            border.width: tile.selected ? Style.space(3) : 0
            border.color: root.highlight
          }

          Image {
            anchors.centerIn: parent
            scale: tile.selected ? 1.08 : 1
            width: overlay.iconSize
            height: overlay.iconSize
            sourceSize.width: overlay.iconSize * 2
            sourceSize.height: overlay.iconSize * 2
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            source: root.iconFor(tile.modelData)
          }

          // A minimized app or window gets a small dot, the way the dock
          // marks one.
          Rectangle {
            visible: tile.modelData.windows.every(function(w) { return w.minimized })
            width: Style.space(6)
            height: width
            radius: width / 2
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(6)
            color: Commons.Color.popups.text
            opacity: 0.6
          }

          // How many windows an app has, when more than one: Down shows them.
          Rectangle {
            readonly property int count: tile.modelData.windows.length
            visible: !root.showingWindows && count > 1
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Style.space(8)
            height: Style.space(20)
            width: Math.max(height, countText.implicitWidth + Style.space(10))
            radius: height / 2
            color: root.highlight
            Text {
              id: countText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(parent.count)
              color: Commons.Color.popups.background
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
              root.hoveredIndex = tile.index
              root.hoveredRow = -1
            }
            onPositionChanged: function(mouse) {
              root.pointerOnTile(tile.index, mapToItem(null, mouse.x, mouse.y))
            }
            onExited: if (root.hoveredIndex === tile.index) root.hoveredIndex = -1
            onClicked: {
              root.selectedIndex = tile.index
              root.commit()
            }
          }
        }
      }

      Text {
        id: label
        anchors.top: strip.bottom
        anchors.topMargin: Style.spacing.sm
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - overlay.pad * 2
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideMiddle
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        text: {
          var item = root.selectedEntry
          if (!item) return ""
          var name = root.nameFor(item)
          if (root.showingWindows) {
            var title = item.windows[0].title
            return title && title !== name ? strings.t("label.window").arg(name).arg(title) : name
          }
          var count = item.windows.length
          return count > 1 ? strings.tn("label.appWindows", count).arg(name).arg(Commons.I18n.formatNumber(count)) : name
        }
      }
    }

    // The help, above the strip because the window row opens under it. Sized to
    // its text, as the strip can be as narrow as one app.
    Rectangle {
      id: help
      visible: root.revealed && root.helpShown
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: card.top
      anchors.bottomMargin: Style.space(14)
      width: Math.min(Math.max(helpKeys.implicitWidth, helpVersion.implicitWidth) + overlay.pad * 2, parent.width - Style.gapsOut * 4)
      height: helpKeys.height + Style.spacing.sm + helpVersion.height + overlay.pad * 2
      radius: Math.max(Style.cornerRadius, Style.space(10))
      color: Commons.Color.popups.background
      border.color: Commons.Color.popups.border
      border.width: Style.normalBorderWidth

      // Swallow clicks on the help itself.
      MouseArea { anchors.fill: parent }

      Text {
        id: helpKeys
        x: overlay.pad
        y: overlay.pad
        width: parent.width - overlay.pad * 2
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        text: strings.t("help.keys")
      }

      Text {
        id: helpVersion
        anchors.top: helpKeys.bottom
        anchors.topMargin: Style.spacing.sm
        x: overlay.pad
        width: parent.width - overlay.pad * 2
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        text: root.installedVersion && root.installedVersion !== root.version
          ? strings.t("help.versionPending").arg(root.version).arg(root.installedVersion)
          : strings.t("help.version").arg(root.version)
      }
    }

    // The window list: pops up under a selected app with more than one window,
    // lined up with its tile. Letting go on a row (or clicking it) switches to
    // that window; letting go on the app goes to its most recent one.
    // A notch on top of the window row pointing at its app, drawn under the
    // row so only its upper half shows.
    Rectangle {
      id: notch
      visible: windowRow.visible
      readonly property int size: Style.space(14)
      width: size
      height: size
      rotation: 45
      x: windowRow.tileCenter - size / 2
      y: windowRow.y - size / 2
      color: Commons.Color.popups.background
      border.color: Commons.Color.popups.border
      border.width: Style.normalBorderWidth
    }

    // The window row: pops up under a selected app with more than one window,
    // lined up with its tile, a live preview of each window, newest first.
    // Letting go on a window (or clicking it) switches to that window; letting
    // go on the app goes to its most recent one.
    Rectangle {
      id: windowRow
      visible: root.revealed && root.listedWindows.length > 1
      readonly property int previewWidth: Style.space(176)
      readonly property int previewHeight: Style.space(110)
      readonly property int cell: previewWidth + Style.space(12)
      readonly property real tileCenter: card.x + strip.x + root.selectedIndex * overlay.tile - strip.contentX + overlay.tile / 2
      width: Math.min(windows.contentWidth + overlay.pad * 2, parent.width - Style.gapsOut * 4)
      height: windows.height + Style.spacing.sm + detail.implicitHeight + overlay.pad * 2
      x: Math.max(Style.gapsOut * 2, Math.min(parent.width - width - Style.gapsOut * 2, tileCenter - width / 2))
      y: card.y + card.height + notch.size
      radius: card.radius
      color: Commons.Color.popups.background
      border.color: Commons.Color.popups.border
      border.width: Style.normalBorderWidth

      // Swallow clicks between windows.
      MouseArea { anchors.fill: parent }

      // Open the row's top border where the notch joins it.
      Rectangle {
        x: windowRow.tileCenter - windowRow.x - width / 2
        y: 0
        width: notch.size * 1.2
        height: Style.normalBorderWidth
        color: Commons.Color.popups.background
      }

      ListView {
        id: windows
        x: overlay.pad
        y: overlay.pad
        width: parent.width - overlay.pad * 2
        height: windowRow.previewHeight + Style.space(12) + Style.font.body * 2 + Style.spacing.sm
        orientation: ListView.Horizontal
        interactive: false
        clip: true
        model: windowRow.visible ? root.listedWindows : []
        currentIndex: root.windowIndex
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Item {
          id: cell
          required property var modelData
          required property int index
          readonly property bool selected: index === root.windowIndex
          width: windowRow.cell
          height: windows.height

          Rectangle {
            id: frame
            x: Style.space(6) - Style.space(4)
            y: 0
            width: windowRow.previewWidth + Style.space(8)
            height: windowRow.previewHeight + Style.space(8)
            radius: Math.max(Style.cornerRadius, Style.space(10))
            color: cell.selected ? Qt.rgba(root.highlight.r, root.highlight.g, root.highlight.b, 0.22) : "transparent"
            border.width: cell.selected ? Style.space(3) : 0
            border.color: root.highlight

            // A still of the window, taken when the row shows. A window that
            // can't be captured (one minimized out of sight) shows its app's
            // icon instead.
            ScreencopyView {
              id: preview
              anchors.centerIn: parent
              width: windowRow.previewWidth
              height: windowRow.previewHeight
              captureSource: root.unlocked && cell.modelData.toplevel ? cell.modelData.toplevel.wayland : null
              live: false
              paintCursor: false
              constraintSize: Qt.size(windowRow.previewWidth * 2, windowRow.previewHeight * 2)
            }

            Image {
              visible: !preview.hasContent
              anchors.centerIn: parent
              width: overlay.iconSize
              height: overlay.iconSize
              sourceSize.width: overlay.iconSize * 2
              sourceSize.height: overlay.iconSize * 2
              fillMode: Image.PreserveAspectFit
              smooth: true
              mipmap: true
              source: root.iconFor(root.selectedEntry)
            }
          }

          Text {
            id: title
            anchors.top: frame.bottom
            anchors.topMargin: Style.spacing.sm
            x: frame.x
            width: frame.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: cell.selected
            text: cell.modelData.title || root.nameFor(root.selectedEntry)
          }

          // Which workspace it is on, or that it is minimized.
          Text {
            anchors.top: title.bottom
            x: frame.x
            width: frame.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            color: Commons.Color.popups.text
            opacity: 0.6
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            text: cell.modelData.minimized ? strings.t("row.minimized") : strings.t("row.workspace").arg(cell.modelData.workspaceName)
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
              root.hoveredRow = cell.index
              root.hoveredIndex = -1
            }
            onExited: if (root.hoveredRow === cell.index) root.hoveredRow = -1
            onPositionChanged: function(mouse) {
              root.pointerOnRow(cell.index, mapToItem(null, mouse.x, mouse.y))
            }
            onClicked: {
              root.windowIndex = cell.index
              root.commit()
            }
          }
        }
      }

      // The full title of the window letting go switches to: the one picked or
      // hovered in the row, else the app's most recent. Under the row, as the
      // app strip has its name line.
      Text {
        id: detail
        anchors.top: windows.bottom
        anchors.topMargin: Style.spacing.sm
        x: overlay.pad
        width: parent.width - overlay.pad * 2
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        maximumLineCount: 3
        elide: Text.ElideRight
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        text: root.selectedWindow ? (root.selectedWindow.title || root.nameFor(root.selectedEntry)) : ""
      }
    }
  }
}

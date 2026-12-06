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

// Tabarchy: a macOS-style app switcher for the Omarchy shell.
//
// Hold Super and tap Tab: a strip of running apps opens in the middle of the
// screen, most recently used first, with the one used before this one
// selected. Tab and Shift+Tab move along it, and letting go of Super switches.
// Alt+Tab is the same strip limited to the windows on the current workspace.
//
// The key bindings live in hypr/tabarchy.lua and drive this service over
// `omarchy-shell tabarchy <method>`. The modifier's release reaches it from
// Hyprland too, so a quick tap that lets go before the strip opens still
// switches.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string pluginId: "tabarchy"

  // Debug log to the shell journal while $XDG_RUNTIME_DIR/tabarchy-debug
  // exists: journalctl --user -t omarchy-shell | grep tabarchy-dbg
  property bool debug: false
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/tabarchy-debug"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.debug = true
    onLoadFailed: root.debug = false
  }
  function dbg(message) {
    if (root.debug) console.log("tabarchy-dbg " + message + " t=" + Date.now())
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

  // ---- Switching ---------------------------------------------------------

  property bool opened: false
  property bool revealed: false
  property string mode: "all"         // "all" (Super+Tab) or "workspace" (Alt+Tab)
  property string grouping: "app"
  property string scope: "all"
  property var windowsSnapshot: []
  property var entries: []
  property int selectedIndex: -1
  readonly property var selectedEntry: selectedIndex >= 0 && selectedIndex < entries.length ? entries[selectedIndex] : null

  // An app opened into its windows (Down), and the app strip to go back to (Up).
  property bool expanded: false
  property var appEntries: []
  property int appIndex: -1
  readonly property bool showingWindows: root.grouping === "window" || root.expanded

  // The selected tile's outline and fill: the theme's accent, as Omarchy's
  // background picker marks its selection.
  readonly property color highlight: Commons.Color.accent

  function rebuild(keepSelection) {
    var previous = keepSelection ? root.selectedEntry : null
    root.entries = Model.buildEntries(root.windowsSnapshot, root.grouping, root.scope, root.here())
    if (keepSelection) root.selectedIndex = Model.indexAfterRegroup(root.entries, previous)
  }

  function step(requestedMode, direction) {
    root.dbg("step " + requestedMode + " " + direction + " opened=" + root.opened)
    var m = requestedMode === "workspace" ? "workspace" : "all"
    if (root.opened && root.mode === m) {
      root.selectedIndex = Model.wrap(root.selectedIndex, direction, root.entries.length)
      // A second Tab means browsing, not a quick switch back: show the strip
      // now rather than at the end of the reveal delay.
      revealTimer.stop()
      root.revealed = true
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
    root.opened = true
    revealTimer.restart()
  }

  function expand() {
    var item = root.selectedEntry
    if (!root.opened || root.expanded || root.grouping !== "app" || !item || item.windows.length < 2) return
    var opened = Model.windowEntries(item, root.activeAddress)
    root.appEntries = root.entries
    root.appIndex = root.selectedIndex
    root.expanded = true
    root.hoveredIndex = -1
    root.pointerOrigin = null
    root.entries = opened.entries
    root.selectedIndex = opened.index
    revealTimer.stop()
    root.revealed = true
  }

  function collapse() {
    if (!root.opened || !root.expanded) return
    root.expanded = false
    root.hoveredIndex = -1
    root.pointerOrigin = null
    root.entries = root.appEntries
    root.selectedIndex = root.appIndex
    root.appEntries = []
  }

  function toggleGrouping() {
    if (!root.opened) return
    root.collapse()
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
    if (!root.opened) return
    var item = root.selectedEntry
    root.close()
    if (item && item.windows.length) root.bringForward(item.windows[0])
  }

  function cancel() {
    root.close()
  }

  // The tile under the pointer, or -1. A click with Super held never reaches the
  // strip (Hyprland's drag bind has it), so the bindings send it here instead.
  property int hoveredIndex: -1

  // Hover selects only once the mouse moves. A strip that opens (or an app that
  // opens into its windows) under a resting pointer must not take the selection
  // from the keyboard.
  property var pointerOrigin: null
  function pointerMovedTo(index, point) {
    if (!root.pointerOrigin) {
      root.pointerOrigin = { x: point.x, y: point.y }
      return
    }
    if (Math.abs(point.x - root.pointerOrigin.x) + Math.abs(point.y - root.pointerOrigin.y) < Style.space(4)) return
    root.hoveredIndex = index
    root.selectedIndex = index
  }

  function click() {
    if (!root.opened) return
    if (root.revealed && root.hoveredIndex >= 0 && root.hoveredIndex < root.entries.length) {
      root.selectedIndex = root.hoveredIndex
      root.commit()
    } else if (root.revealed) {
      root.cancel()
    }
  }

  // Super + ` regroups an open strip; otherwise it is the Quake console, as in
  // Omarchy's own binding (default/hypr/bindings/tiling.lua).
  function grave() {
    if (root.opened) root.toggleGrouping()
    else Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"qconsole\")")
  }

  function close() {
    revealTimer.stop()
    root.opened = false
    root.revealed = false
    root.entries = []
    root.windowsSnapshot = []
    root.selectedIndex = -1
    root.hoveredIndex = -1
    root.pointerOrigin = null
    root.expanded = false
    root.appEntries = []
    root.appIndex = -1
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
    onTriggered: if (root.opened) root.revealed = true
  }

  // The key bindings (hypr/tabarchy.lua) reach these through Hyprland's
  // global dispatcher, hl.dsp.global("tabarchy:<name>"): no process per key
  // press, and the calls arrive in the order the keys were pressed.
  GlobalShortcut { appid: "tabarchy"; name: "next-all"; description: "Tabarchy: next app"; onPressed: root.step("all", 1) }
  GlobalShortcut { appid: "tabarchy"; name: "prev-all"; description: "Tabarchy: previous app"; onPressed: root.step("all", -1) }
  GlobalShortcut { appid: "tabarchy"; name: "next-workspace"; description: "Tabarchy: next window on this workspace"; onPressed: root.step("workspace", 1) }
  GlobalShortcut { appid: "tabarchy"; name: "prev-workspace"; description: "Tabarchy: previous window on this workspace"; onPressed: root.step("workspace", -1) }
  GlobalShortcut { appid: "tabarchy"; name: "click"; description: "Tabarchy: click while switching"; onPressed: root.click() }
  GlobalShortcut { appid: "tabarchy"; name: "expand"; description: "Tabarchy: show the selected app's windows"; onPressed: root.expand() }
  GlobalShortcut { appid: "tabarchy"; name: "collapse"; description: "Tabarchy: back to apps"; onPressed: root.collapse() }
  GlobalShortcut { appid: "tabarchy"; name: "grave"; description: "Tabarchy: apps or windows while switching, else the Quake console"; onPressed: root.grave() }
  // Bound to the modifier's release. Both signals are taken (the dispatch from
  // a release bind may arrive as either); the second finds the strip closed.
  GlobalShortcut { appid: "tabarchy"; name: "commit-all"; description: "Tabarchy: switch on Super release"; onPressed: root.commitFor("all"); onReleased: root.commitFor("all") }
  GlobalShortcut { appid: "tabarchy"; name: "commit-workspace"; description: "Tabarchy: switch on Alt release"; onPressed: root.commitFor("workspace"); onReleased: root.commitFor("workspace") }

  // The same over omarchy-shell, for scripts and testing:
  //   omarchy-shell tabarchy next all | prev workspace | commit | status
  ShellIpc {
    target: "tabarchy"

    function next(mode: string): void { root.step(mode, 1) }
    function prev(mode: string): void { root.step(mode, -1) }
    function commit(): void { root.commit() }
    function cancel(): void { root.cancel() }
    function toggleGrouping(): void { root.toggleGrouping() }
    function expand(): void { root.expand() }
    function collapse(): void { root.collapse() }
    function status(): string {
      return JSON.stringify({
        opened: root.opened,
        revealed: root.revealed,
        mode: root.mode,
        grouping: root.grouping,
        expanded: root.expanded,
        scope: root.scope,
        selectedIndex: root.selectedIndex,
        entries: root.entries.map(function(e) {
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
    // Mapped as soon as a switch starts, so it holds the keyboard and sees the
    // modifier let go even on a quick tap; Hyprland's own release bind doesn't
    // fire after Tab was pressed during the hold. The strip itself stays
    // invisible until revealTimer, so a quick tap draws nothing.
    shown: root.opened
    WlrLayershell.namespace: "tabarchy"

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
        else if (key === Qt.Key_Right || key === Qt.Key_Tab) root.step(root.mode, 1)
        else if (key === Qt.Key_Left || key === Qt.Key_Backtab) root.step(root.mode, -1)
        else if (key === Qt.Key_Down) root.expand()
        else if (key === Qt.Key_Up) root.collapse()
        else if (key === Qt.Key_Return || key === Qt.Key_Enter) root.commit()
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
            color: tile.selected ? Qt.rgba(root.highlight.r, root.highlight.g, root.highlight.b, 0.22) : "transparent"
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
            onEntered: root.hoveredIndex = tile.index
            onPositionChanged: function(mouse) {
              var p = mapToItem(null, mouse.x, mouse.y)
              root.pointerMovedTo(tile.index, p)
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
  }
}

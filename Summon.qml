import QtQuick
import Quickshell

// Tabanarchy declares the "menu" kind for the shell's icon library (the one the
// dock resolves icons with), and a menu needs an entry point. Summoning it
// (omarchy-shell shell summon tabanarchy) opens the switcher held by the service
// in Tabanarchy.qml, as if Super + Tab were pressed and released straight away
// onto the strip: it stays open for arrows, Return or a click.
Item {
  property var shell: null
  property var manifest: null

  function open(payloadJson) {
    Quickshell.execDetached(["omarchy-shell", "-q", "tabanarchy", "next", "all"])
  }

  function close() {}
  function toggle(payloadJson) { open(payloadJson) }
}

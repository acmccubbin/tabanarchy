// Run: node tests/model.test.js
// Loads Model.js (a QML ".pragma library" file) into a plain node context.
const fs = require("fs")
const path = require("path")
const vm = require("vm")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const M = {}
vm.createContext(M)
vm.runInContext(source, M)

// Values made inside the vm context have its own prototypes, so compare as JSON.
const eq = (a, b) => assert.strictEqual(JSON.stringify(a), JSON.stringify(b))

let failures = 0
function test(name, fn) {
  try { fn(); console.log("ok   " + name) } catch (e) { failures++; console.log("FAIL " + name + "\n     " + e.message) }
}

const W = (address, key, ws, recency, extra) => Object.assign(
  { address, appId: key, key, title: key + " " + address, workspaceId: ws, workspaceName: String(ws), monitorName: ws <= 5 ? "eDP-1" : "DP-1", minimized: false, dialog: false, recency }, extra || {})

const windows = [
  W("0xa1", "chrome", 1, 2),
  W("0xa2", "chrome", 2, 0),        // focused
  W("0xb1", "foot", 1, 1),
  W("0xc1", "folio", 6, 3),
  W("0xd1", "plexamp", -98, 4, { workspaceName: "special:minimized", minimized: true }),
  W("0xe1", "foot", -99, 5, { workspaceName: "special:qconsole" }),   // Quake console: left out
  W("0xf1", "chrome", 2, 6, { dialog: true }),                         // dialog: left out
  W("0xg1", "obsidian", 3, -1),                                          // unknown recency: last
]
const here = { workspaceId: 1, monitorName: "eDP-1" }

test("app grouping: one entry per app, most recent first", () => {
  const e = M.buildEntries(windows, "app", "all", here)
  eq(e.map(x => x.key), ["chrome", "foot", "folio", "plexamp", "obsidian"])
  eq(e[0].windows.map(w => w.address), ["0xa2", "0xa1"])
})

test("window grouping: one entry per window, most recent first", () => {
  const e = M.buildEntries(windows, "window", "all", here)
  eq(e.map(x => x.windows[0].address), ["0xa2", "0xb1", "0xa1", "0xc1", "0xd1", "0xg1"])
})

test("workspace scope: this workspace only, no minimized", () => {
  const e = M.buildEntries(windows, "window", "workspace", here)
  eq(e.map(x => x.windows[0].address), ["0xb1", "0xa1"])
})

test("monitor scope: this monitor only", () => {
  const e = M.buildEntries(windows, "app", "monitor", here)
  eq(e.map(x => x.key), ["chrome", "foot", "obsidian"])
})

test("initial selection: second entry when the first is in use", () => {
  const e = M.buildEntries(windows, "app", "all", here)
  assert.strictEqual(M.initialIndex(e, "0xa2", 1), 1)
  assert.strictEqual(M.initialIndex(e, "0xzz", 1), 0)   // focus elsewhere (e.g. an empty workspace)
  assert.strictEqual(M.initialIndex(e, "0xa2", -1), e.length - 1)
  assert.strictEqual(M.initialIndex([], "0xa2", 1), -1)
  assert.strictEqual(M.initialIndex(e.slice(0, 1), "0xa2", 1), 0)
})

test("wrap moves both ways around the strip", () => {
  assert.strictEqual(M.wrap(4, 1, 5), 0)
  assert.strictEqual(M.wrap(0, -1, 5), 4)
  assert.strictEqual(M.wrap(2, 1, 5), 3)
  assert.strictEqual(M.wrap(0, 1, 0), -1)
})

test("regroup keeps the selected window", () => {
  const apps = M.buildEntries(windows, "app", "all", here)
  const wins = M.buildEntries(windows, "window", "all", here)
  assert.strictEqual(M.indexAfterRegroup(wins, apps[1]), 1)              // foot -> its window
  assert.strictEqual(wins[M.indexAfterRegroup(wins, apps[0])].windows[0].address, "0xa2")
  assert.strictEqual(apps[M.indexAfterRegroup(apps, wins[2])].key, "chrome") // 0xa1 -> chrome
})

test("settings: defaults per mode, and overrides", () => {
  eq(M.settingsFor("all", {}), { grouping: "app", scope: "all" })
  eq(M.settingsFor("workspace", {}), { grouping: "window", scope: "workspace" })
  eq(M.settingsFor("all", { grouping: "window", scope: "monitor" }), { grouping: "window", scope: "monitor" })
  eq(M.settingsFor("all", { grouping: "bogus", scope: 7 }), { grouping: "app", scope: "all" })
  eq(M.settingsFor("workspace", { workspaceGrouping: "app", workspaceScope: "monitor" }), { grouping: "app", scope: "monitor" })
})

test("history: seeded from focusHistoryID, touched to the front", () => {
  const seeded = M.seedHistory([{ address: "0xB", focusHistoryID: 1 }, { address: "0xa", focusHistoryID: 0 }, { address: "", focusHistoryID: 2 }, { address: "0xc" }])
  eq(seeded, ["0xa", "0xb"])
  eq(M.touchHistory(seeded, "0xB"), ["0xb", "0xa"])
  eq(M.touchHistory(seeded, "not-hex"), seeded)
  assert.strictEqual(M.touchHistory(["0x1", "0x2", "0x3"], "0x4", 2).length, 2)
})

test("addresses normalize, junk is rejected", () => {
  assert.strictEqual(M.normalizeAddress("55EA9be39ff0"), "0x55ea9be39ff0")
  assert.strictEqual(M.normalizeAddress(" 0xABC "), "0xabc")
  assert.strictEqual(M.normalizeAddress("0x12; rm -rf"), "")
  assert.strictEqual(M.normalizeAddress(""), "")
})

test("opening an app lists its windows, skipping the focused one", () => {
  const apps = M.buildEntries(windows, "app", "all", here)
  const chrome = M.windowEntries(apps[0], "0xa2")
  eq(chrome.entries.map(x => x.windows[0].address), ["0xa2", "0xa1"])
  assert.strictEqual(chrome.index, 1)
  assert.strictEqual(M.windowEntries(apps[0], "0xb1").index, 0)
  assert.strictEqual(M.windowEntries(apps[1], "0xb1").index, 0)     // a single window stays selected
  assert.strictEqual(M.windowEntries(null, "").index, -1)
})

test("window row: down enters and stays, up leaves", () => {
  assert.strictEqual(M.windowStep(-1, 1, 3, 1), 1)
  assert.strictEqual(M.windowStep(-1, -1, 3, 1), -1)
  assert.strictEqual(M.windowStep(2, 1, 3, 1), 2)
  assert.strictEqual(M.windowStep(2, -1, 3, 1), -1)
  assert.strictEqual(M.windowStep(-1, 1, 2, 5), 1)
  assert.strictEqual(M.windowStep(-1, 1, 0, 0), -1)
})

test("the version in the code is the one in the manifest", () => {
  const root = path.join(__dirname, "..")
  const code = fs.readFileSync(path.join(root, "Tabanarchy.qml"), "utf8").match(/property string version: "([^"]+)"/)
  assert.strictEqual(code && code[1], JSON.parse(fs.readFileSync(path.join(root, "manifest.json"), "utf8")).version)
})

console.log(failures ? failures + " failed" : "all passed")
process.exit(failures ? 1 : 0)

const assert = require("node:assert/strict")
const test = require("node:test")
const menu = require("../plugins/denon.menu/MenuModel.js")
const labels = require("../plugins/denon.bar/i18n/it.json")
const t = key => labels[key] || key

test("translate labels without changing menu actions or routes", () => {
  const item = menu.normalizeItem("tools", {
    label: "Utilities", action: "open-tools", aliases: ["toolbox"], searchTerms: ["software"]
  })
  const catalog = { tools: { label: "Strumenti", action: "ignore" } }
  const { items, itemOrder } = menu.localizedMenu([item], [], catalog, true, "it", t)
  assert.equal(items.tools.label, "Strumenti")
  for (const word of ["strumenti", "utilities", "software"])
    assert.ok(menu.matchesQuery(items.tools, word, true))
  assert.equal(menu.resolveRoute(items, itemOrder, "toolbox"), "tools")
  assert.equal(items.tools.action, "open-tools")
  assert.equal(item.label, "Utilities")
  assert.deepEqual(item.searchTerms, ["software"])
})

test("preserve custom names, actions and menu branding", () => {
  const rows = [menu.normalizeItem("setup", { label: "Setup" })]
  const custom = [menu.normalizeItem("root", { label: "Go", title: "Work" }),
                  menu.normalizeItem("setup", { label: "Mine", action: "custom" })]
  const catalog = { root: { label: "Vai" }, setup: { label: "Impostazioni" } }
  const { items } = menu.localizedMenu(rows, custom, catalog, false, "it", t)
  assert.equal(items.root.label, "Go")
  assert.equal(items.root.title, "Work")
  assert.equal(items.setup.label, "Mine")
  assert.equal(items.setup.action, "custom")
})

test("offer the two fixed language choices only when supported", () => {
  const { items } = menu.localizedMenu([], [], {}, true, "it", t)
  const route = "pebble-language"
  assert.equal(items[route].label, "Lingua")
  assert.ok(menu.matchesQuery(items[route], "language", true))
  for (const code of ["it", "en"]) {
    const row = items[route + "." + code]
    assert.equal(row.parent, route)
    assert.equal(row.action, "~/.local/bin/pebble-language " + code)
    assert.equal(row.icon === "✓", code === "it")
  }
  const rows = [menu.normalizeItem("setup", { label: "Setup" })]
  assert.deepEqual(menu.localizedMenu(rows, [], {}, false, "en", key => key),
                   menu.mergeMenuSources(rows, []))
})

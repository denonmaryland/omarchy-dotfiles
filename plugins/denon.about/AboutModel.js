.pragma library

// denon.about: turns about-sample.sh's key=value lines into the rows of the
// About card (Paper page 9, X7). Pure functions, no Qt.

function parse(text) {
  var out = {}
  String(text || "").split("\n").forEach(function(line) {
    var i = line.indexOf("=")
    if (i > 0) out[line.slice(0, i)] = line.slice(i + 1).trim()
  })
  return out
}

function identity(text) { return text }

function machine(s, tr) {
  var t = tr || identity
  var host = s.host || ""
  var model = s.model || ""
  if (model && s.vendor && model.toLowerCase().indexOf(s.vendor.toLowerCase()) !== 0 && model.length < 18) model = s.vendor + " " + model
  var kind = s.chassis && /^(laptop|desktop|tablet|server|convertible|handset)$/.test(s.chassis) ? s.chassis : ""
  var tail = model ? (kind && kind !== "laptop" && kind !== "desktop" ? model + " " + kind : model) : (kind ? kind.charAt(0).toUpperCase() + kind.slice(1) : "")
  if (host && tail) return host + " · " + tail
  return host || tail || t("This machine")
}

function processor(s, tr) {
  var t = tr || identity
  var parts = []
  var cores = parseInt(s.cores, 10), threads = parseInt(s.threads, 10)
  if (cores > 0) parts.push(cores + t("-core"))
  if (threads > 0 && threads !== cores) parts.push(threads + t(" threads"))
  var mhz = parseFloat(s.max_mhz)
  if (mhz > 0) parts.push((mhz / 1000).toFixed(1) + " GHz")
  return parts.length ? parts.join(", ") : (s.cpu_model || "")
}

// The model name without the maker's trademark noise, for Copy details.
function cpuName(s) {
  return String(s.cpu_model || "").replace(/\((R|TM)\)/g, "").replace(/ w\/ .*$/, "").replace(/\s+/g, " ").trim()
}

function memory(s) {
  var kb = parseInt(s.mem_kb, 10)
  if (!(kb > 0)) return ""
  var gib = kb / 1048576
  // MemTotal is what the kernel keeps after firmware and graphics take their
  // share, so round up to the size that was bought.
  var step = gib > 64 ? 16 : gib > 8 ? 4 : 1
  return Math.ceil(gib / step) * step + " GB"
}

function display(s, tr) {
  var t = tr || identity
  var d = String(s.display || "").split("@")
  if (d.length < 2 || !d[0]) return ""
  var size = d[0].replace("x", " × ")
  var out = size + ", " + d[1] + " Hz"
  var scale = parseFloat(d[2])
  if (scale > 0 && scale !== 1) out += ", " + Math.round(scale * 100) + "%"
  var screens = parseInt(s.screens, 10)
  if (screens > 1) out += " · " + screens + t(" screens")
  return out
}

function kernel(s) {
  var k = String(s.kernel || "")
  if (!k) return ""
  var m = k.match(/^(\d+\.\d+(?:\.\d+)?)/)
  var v = m ? m[1] : k
  return "Linux " + v + (/-lts$/.test(k) ? " LTS" : "")
}

function uptime(s, tr) {
  var t = tr || identity
  var sec = Math.floor(parseFloat(s.uptime) || 0)
  var d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60)
  function n(v, one, many) { return v + " " + t(v === 1 ? one : many) }
  if (d > 0) return h > 0 ? n(d, "day", "days") + ", " + n(h, "hour", "hours") : n(d, "day", "days")
  if (h > 0) return m > 0 ? n(h, "hour", "hours") + ", " + n(m, "minute", "minutes") : n(h, "hour", "hours")
  return n(Math.max(1, m), "minute", "minutes")
}

function shell(s, tr) {
  var t = tr || identity
  return t("Omarchy shell on Hyprland") + (s.hyprland ? " " + s.hyprland.replace(/^v/, "") : "")
}

function theme(s, light, tr) {
  var t = tr || identity
  var name = s.theme || ""
  if (!name) return ""
  return name + ", " + (light ? t("light") : t("dark"))
}

function version(s, tr) {
  var t = tr || identity
  var v = String(s.omarchy || "").replace(/-\d+$/, "")
  var line = v ? t("Version ") + v : t("Version unknown")
  if (s.channel && s.channel !== "stable") line += " (" + s.channel + ")"
  return line
}

function rows(s, light, tr) {
  var t = tr || identity
  return [
    { label: t("Machine"), value: machine(s, tr) },
    { label: t("Processor"), value: processor(s, tr) },
    { label: t("Memory"), value: memory(s) },
    { label: t("Graphics"), value: s.gpu || "" },
    { label: t("Display"), value: display(s, tr) },
    { label: "Kernel", value: kernel(s), mono: true },
    { label: t("Uptime"), value: uptime(s, tr), mono: true },
    { label: "Shell", value: shell(s, tr) },
    { label: t("Theme"), value: theme(s, light, tr) }
  ].filter(function(r) { return r.value !== "" })
}

// Copy details: the same rows as plain text, with the full processor name.
function details(s, light, tr) {
  var t = tr || identity
  var lines = ["Omarchy " + version(s, tr).replace(t("Version "), "")]
  rows(s, light, tr).forEach(function(r) {
    var v = r.value
    if (r.label === t("Processor") && cpuName(s)) v = cpuName(s) + " (" + v + ")"
    lines.push(r.label + ": " + v)
  })
  return lines.join("\n") + "\n"
}

.pragma library

// ~/.config/omarchy/sl7-lock.json. A missing or invalid file, and any missing
// or invalid key, means the default.
function defaults() {
  return { clock: true, date: true, background: "desktop" }
}

function parse(text) {
  var settings = defaults()
  var raw = null
  try {
    raw = JSON.parse(String(text || ""))
  } catch (e) {
    return settings
  }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return settings

  if (typeof raw.clock === "boolean") settings.clock = raw.clock
  if (typeof raw.date === "boolean") settings.date = raw.date
  if (raw.background === "desktop" || raw.background === "wallpaper") settings.background = raw.background
  return settings
}

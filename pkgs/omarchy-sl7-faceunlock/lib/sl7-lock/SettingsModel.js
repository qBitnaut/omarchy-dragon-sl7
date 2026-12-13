.pragma library

// ~/.config/omarchy/sl7-lock.json. A missing or invalid file, and any missing
// or invalid key, means the default. Read by the lock and by the settings
// window.
var passwordStyles = ["theme", "pill", "underline", "filled"]
var pictureExtensions = ["png", "jpg", "jpeg", "webp", "svg", "gif", "bmp"]
// blur is a percentage of the default strength, dim of the theme background
// laid over the image. LockView enforces the desktop floors itself as well.
var blurRange = { min: 50, max: 150 }
var dimRange = { min: 0, desktopMin: 20, max: 90, desktopDefault: 45 }

// dim null: 45 over the desktop still, none over the wallpaper.
function defaults() {
  return {
    clock: true, date: true, background: "desktop", battery: false, user: false,
    userName: "", picture: "", passwordStyle: "theme", blur: 100, dim: null
  }
}

function clamp(value, min, max) {
  return Math.round(Math.max(min, Math.min(max, value)))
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
  if (typeof raw.battery === "boolean") settings.battery = raw.battery
  if (typeof raw.user === "boolean") settings.user = raw.user
  if (typeof raw.userName === "string") settings.userName = raw.userName.slice(0, 64)
  if (typeof raw.picture === "string" && raw.picture.length <= 4096) settings.picture = raw.picture
  if (passwordStyles.indexOf(raw.passwordStyle) >= 0) settings.passwordStyle = raw.passwordStyle
  if (typeof raw.blur === "number" && isFinite(raw.blur)) settings.blur = clamp(raw.blur, blurRange.min, blurRange.max)
  if (typeof raw.dim === "number" && isFinite(raw.dim)) settings.dim = clamp(raw.dim, dimRange.min, dimRange.max)
  return settings
}

// The dim in percent that the lock draws for these settings.
function effectiveDim(settings) {
  var desktop = settings.background === "desktop"
  if (settings.dim === null) return desktop ? dimRange.desktopDefault : 0
  return desktop ? Math.max(dimRange.desktopMin, settings.dim) : settings.dim
}

// A local image file as a URL, or "" for anything else: only absolute paths
// (or ~/) with an image extension, so never a network or device path.
function pictureUrl(path, home) {
  var p = String(path || "")
  if (p.indexOf("~/") === 0) p = home + p.slice(1)
  if (p.charAt(0) !== "/" || p.indexOf("/dev/") === 0 || p.indexOf("/proc/") === 0) return ""
  if (pictureExtensions.indexOf(p.slice(p.lastIndexOf(".") + 1).toLowerCase()) < 0) return ""
  try {
    return "file://" + p.split("/").map(encodeURIComponent).join("/")
  } catch (e) {
    return ""
  }
}

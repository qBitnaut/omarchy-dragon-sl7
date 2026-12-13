.pragma library

// Edits of sl7-lock.json for the settings window. Keys this window does not
// know are carried over untouched. null: the text is not a JSON object, so it
// is left alone rather than overwritten.
function object(text) {
  if (String(text || "").trim() === "") return {}
  try {
    var raw = JSON.parse(text)
    return raw && typeof raw === "object" && !Array.isArray(raw) ? raw : null
  } catch (e) {
    return null
  }
}

function serialize(raw) {
  return JSON.stringify(raw, null, 2) + "\n"
}

function update(text, key, value) {
  var raw = object(text)
  if (raw === null) return null
  raw[key] = value
  return serialize(raw)
}

// Back to the defaults by dropping the known keys.
function reset(text, keys) {
  var raw = object(text)
  if (raw === null) return null
  for (var i = 0; i < keys.length; i++) delete raw[keys[i]]
  return serialize(raw)
}

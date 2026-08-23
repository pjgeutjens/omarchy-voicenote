.pragma library

function parse(raw, nowMs) {
  var text = String(raw || "").trim()
  var parts = text.split("\t")
  var phase = parts[0]
  var current = Number(nowMs)
  if (!isFinite(current)) current = Date.now()

  if (["idle", "recording", "transcribing", "error"].indexOf(phase) >= 0
      && parts.length === 1) {
    return { phase: phase, generation: "", expiresAt: 0 }
  }

  if (["success", "cancelled"].indexOf(phase) >= 0 && parts.length === 3
      && /^[A-Za-z0-9._-]+$/.test(parts[1])
      && /^[1-9][0-9]{9,15}$/.test(parts[2])) {
    var expiresAt = Number(parts[2])
    if (isFinite(expiresAt) && expiresAt > current) {
      return { phase: phase, generation: parts[1], expiresAt: expiresAt }
    }
  }

  return { phase: "idle", generation: "", expiresAt: 0 }
}

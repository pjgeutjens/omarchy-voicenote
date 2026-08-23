.pragma library

function normalizePhase(value) {
  var phase = String(value || "")
  if (["idle", "recording", "transcribing", "success", "cancelled", "error"].indexOf(phase) < 0)
    return "idle"
  return phase
}

function icon(value) {
  switch (normalizePhase(value)) {
  case "recording": return "󰕽"
  case "transcribing": return "󰔟"
  case "success": return "󰄬"
  case "cancelled": return "󰜺"
  case "error": return "󰅖"
  default: return "󱀡"
  }
}

function tooltip(value, ready) {
  switch (normalizePhase(value)) {
  case "recording": return "Recording voice note…"
  case "transcribing": return "Transcribing voice note…"
  case "success": return "Voice note added"
  case "cancelled": return "No voice note created"
  case "error":
    return ready === false
      ? "Voice note failed · Setup needs attention"
      : "Voice note failed · Open for details"
  default:
    return ready === false
      ? "Voice Notes setup needs attention"
      : "Voice notes · Right-click to open target file"
  }
}

function colorRole(value) {
  switch (normalizePhase(value)) {
  case "recording":
  case "error": return "urgent"
  case "success": return "accent"
  default: return "foreground"
  }
}

function active(value) {
  return normalizePhase(value) !== "idle"
}

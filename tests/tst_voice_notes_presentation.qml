import QtQuick
import QtTest

// Verify bar presentation, transient phases, and shared-component text safety.
import "../VoiceNotesPresentation.js" as Presentation
import "../VoiceNotesPhase.js" as PhaseState
import "../VoiceNotesText.js" as SafeText

TestCase {
  name: "VoiceNotesPresentation"

  function test_phasePresentation_data() {
    return [
      { tag: "idle", phase: "idle", icon: "󱀡", tooltip: "Voice notes · Right-click to open target file", role: "foreground", active: false },
      { tag: "recording", phase: "recording", icon: "󰕽", tooltip: "Recording voice note…", role: "urgent", active: true },
      { tag: "transcribing", phase: "transcribing", icon: "󰔟", tooltip: "Transcribing voice note…", role: "foreground", active: true },
      { tag: "success", phase: "success", icon: "󰄬", tooltip: "Voice note added", role: "accent", active: true },
      { tag: "cancelled", phase: "cancelled", icon: "󰜺", tooltip: "No voice note created", role: "foreground", active: true },
      { tag: "error", phase: "error", icon: "󰅖", tooltip: "Voice note failed · Open for details", role: "urgent", active: true }
    ]
  }

  function test_phasePresentation(data) {
    compare(Presentation.icon(data.phase), data.icon)
    compare(Presentation.tooltip(data.phase, true), data.tooltip)
    compare(Presentation.colorRole(data.phase), data.role)
    compare(Presentation.active(data.phase), data.active)
  }

  function test_unknownPhaseFallsBackToIdle() {
    compare(Presentation.normalizePhase("surprise"), "idle")
    compare(Presentation.icon("surprise"), "󱀡")
  }

  function test_markupSafeText() {
    compare(SafeText.markupSafeText("<img src=https://example.invalid/a>&ok"),
      "‹img src=https://example.invalid/a›＆ok")
    compare(SafeText.markupSafeText("safe\u0000\u0007 text"), "safe text")
  }

  function test_idleSetupWarning() {
    compare(Presentation.tooltip("idle", false),
      "Voice Notes setup needs attention")
  }

  function test_failedCaptureWithBrokenSetup() {
    compare(Presentation.tooltip("error", false),
      "Voice note failed · Setup needs attention")
  }

  function test_phaseRecord_data() {
    return [
      { tag: "idle", raw: "idle", now: 1000, phase: "idle", generation: "", expiresAt: 0 },
      { tag: "recording", raw: "recording", now: 1000, phase: "recording", generation: "", expiresAt: 0 },
      { tag: "fresh success", raw: "success\tcapture.abc.txt\t2000000000000", now: 1999999999000,
        phase: "success", generation: "capture.abc.txt", expiresAt: 2000000000000 },
      { tag: "expired success", raw: "success\tcapture.abc.txt\t2000000000000", now: 2000000000000,
        phase: "idle", generation: "", expiresAt: 0 },
      { tag: "fresh cancellation", raw: "cancelled\tcapture.abc.txt\t2000000000000", now: 1999999999000,
        phase: "cancelled", generation: "capture.abc.txt", expiresAt: 2000000000000 },
      { tag: "expired cancellation", raw: "cancelled\tcapture.abc.txt\t2000000000000", now: 2000000000000,
        phase: "idle", generation: "", expiresAt: 0 },
      { tag: "legacy success", raw: "success", now: 1000, phase: "idle", generation: "", expiresAt: 0 },
      { tag: "bad deadline", raw: "success\tcapture.abc.txt\tbanana", now: 1000,
        phase: "idle", generation: "", expiresAt: 0 }
    ]
  }

  function test_phaseRecord(data) {
    var parsed = PhaseState.parse(data.raw, data.now)
    compare(parsed.phase, data.phase)
    compare(parsed.generation, data.generation)
    compare(parsed.expiresAt, data.expiresAt)
  }
}

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "VoiceNotesPhase.js" as PhaseState
import "VoiceNotesText.js" as SafeText

Item {
  id: root

  property bool installed: false
  property bool panelOpen: false
  property bool initialized: false
  property bool recording: false
  property bool processing: false
  property string phase: "idle"
  property string phaseGeneration: ""
  property double phaseExpiresAt: 0
  property bool ready: false
  // Reading state is a background poll and must not disable focused editors.
  // Only a setting-changing action should temporarily lock the fields.
  property bool refreshing: stateProcess.running
  property bool busy: actionProcess.running
  property int recentCount: 5
  property string target: ""
  property string lineTemplate: ""
  property string binding: ""
  property bool bindingOverride: false
  property var recentNotes: []
  property var doctorChecks: []
  property var blockingFailures: []
  property var disclosedWrites: []
  property string assurance: ""
  property string pipelineError: ""
  property string lastError: ""
  property string _stateOutput: ""
  property string _stateError: ""
  property string _actionOutput: ""
  property string _actionError: ""
  property string _actionKind: ""
  property string _actionValue: ""
  signal bindingApplied(bool success)
  signal bindingConflict(string shortcut, string detail)
  signal targetPickerFinished()
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME")
    || Quickshell.env("HOME") + "/.local/state"
  readonly property string pluginRoot: Quickshell.env("HOME")
    + "/.config/omarchy/plugins/io.github.pjgeutjens.voicenotes"
  readonly property string voiceNotesCommand: pluginRoot + "/bin/voice-notes"
  readonly property string phaseStatePath: stateHome + "/voice-notes/phase"

  function plainText(raw) {
    return SafeText.plainText(raw)
  }

  // Shared Omarchy components can choose their own text format. Only send
  // values through this helper if a command-derived string must enter one.
  function markupSafeText(raw) {
    return SafeText.markupSafeText(raw)
  }

  function elideError(raw) {
    var clean = root.plainText(raw).replace(/\s+/g, " ").trim()
    return clean.length > 220 ? clean.substring(0, 217) + "…" : clean
  }

  function refresh() {
    if (!root.installed || stateProcess.running || actionProcess.running) return
    root._stateOutput = ""
    root._stateError = ""
    stateProcess.command = [root.voiceNotesCommand, "state", String(root.recentCount)]
    stateProcess.running = true
  }

  function applyPhase(raw) {
    var value = PhaseState.parse(raw, Date.now())
    root.phaseGeneration = value.generation
    root.phaseExpiresAt = value.expiresAt
    root.phase = value.phase
    root.recording = value.phase === "recording"
    root.processing = value.phase === "transcribing"
  }

  function applyState(raw) {
    try {
      var value = JSON.parse(String(raw || ""))
      if (!value || typeof value.target !== "string" || typeof value.template !== "string"
          || typeof value.binding !== "string"
          || typeof value.bindingOverride !== "boolean"
          || typeof value.phase !== "string"
          || typeof value.phaseRecord !== "string"
          || !value.doctor || typeof value.doctor.ready !== "boolean"
          || !(value.doctor.checks instanceof Array)
          || !(value.doctor.writes instanceof Array)
          || !(value.recent instanceof Array)) {
        throw new Error("unexpected state shape")
      }

      var notes = []
      for (var i = 0; i < value.recent.length; i++)
        notes.push(root.plainText(value.recent[i]))

      var checks = []
      var failures = []
      for (var j = 0; j < value.doctor.checks.length; j++) {
        var rawCheck = value.doctor.checks[j] || {}
        var check = {
          id: root.plainText(rawCheck.id),
          label: root.plainText(rawCheck.label),
          ok: rawCheck.ok === true,
          blocking: rawCheck.blocking === true,
          detail: root.plainText(rawCheck.detail)
        }
        checks.push(check)
        if (check.blocking && !check.ok) failures.push(check)
      }

      var writes = []
      for (var k = 0; k < value.doctor.writes.length; k++) {
        var rawWrite = value.doctor.writes[k] || {}
        writes.push({
          path: root.plainText(rawWrite.path),
          when: root.plainText(rawWrite.when)
        })
      }

      root.target = root.plainText(value.target)
      root.lineTemplate = root.plainText(value.template)
      root.binding = root.plainText(value.binding)
      root.bindingOverride = value.bindingOverride
      root.applyPhase(value.phaseRecord)
      root.ready = value.doctor.ready === true
      root.recentNotes = notes
      root.doctorChecks = checks
      root.blockingFailures = failures
      root.disclosedWrites = writes
      root.assurance = root.plainText(value.doctor.assurance)
      root.pipelineError = root.plainText(value.pipelineError)
      root.lastError = ""
      root.initialized = true
    } catch (error) {
      root.lastError = "Could not read voice-note state: " + root.elideError(error)
    }
  }

  function runAction(arguments, kind, value) {
    if (!root.installed || actionProcess.running || stateProcess.running) return false
    root._actionOutput = ""
    root._actionError = ""
    root._actionKind = String(kind || "")
    root._actionValue = String(value || "")
    root.lastError = ""
    actionProcess.command = [root.voiceNotesCommand].concat(arguments)
    actionProcess.running = true
    return true
  }

  function setTarget(value) {
    root.runAction(["target", String(value || "")], "target")
  }

  function pickTarget() {
    return root.runAction(["pick-target"], "pick-target")
  }

  function setTemplate(value) {
    root.runAction(["template", String(value || "")], "template")
  }

  function setBinding(value) {
    var shortcut = String(value || "")
    return root.runAction(["binding", shortcut], "binding", shortcut)
  }

  function overrideBinding(value) {
    var shortcut = String(value || "")
    return root.runAction(["binding", "--override", shortcut], "binding", shortcut)
  }

  function clearBinding() {
    return root.runAction(["binding", "--clear"], "binding", "")
  }

  function acknowledgePhase() {
    if (!root.installed || root.phase !== "error" || acknowledgeProcess.running) return
    acknowledgeProcess.command = [root.voiceNotesCommand, "acknowledge"]
    acknowledgeProcess.running = true
  }

  function setRecentCount(value) {
    var next = Math.max(1, Math.min(10, Math.round(Number(value) || 5)))
    if (next === root.recentCount) return
    root.recentCount = next
    root.refresh()
  }

  Timer {
    id: transientPhaseExpiryTimer
    interval: Math.max(1, Math.min(2147483647, root.phaseExpiresAt - Date.now()))
    repeat: false
    running: (root.phase === "success" || root.phase === "cancelled")
      && root.phaseExpiresAt > Date.now()
    onTriggered: {
      root.applyPhase("idle")
      root.refresh()
    }
  }

  Timer {
    interval: 2000
    repeat: true
    running: root.panelOpen
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  FileView {
    id: phaseStateFile
    path: root.phaseStatePath
    watchChanges: true
    printErrors: false
    onLoaded: root.applyPhase(text())
    onLoadFailed: root.applyPhase("idle")
    onFileChanged: reload()
  }

  Process {
    id: whichProcess
    running: true
    command: ["test", "-x", root.voiceNotesCommand]
    onExited: function(exitCode) {
      root.installed = exitCode === 0
      if (root.installed) root.refresh()
      else root.lastError = "Bundled Voice Notes helper is missing"
    }
  }

  Process {
    id: stateProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: stateStdout
      waitForEnd: true
      onStreamFinished: root._stateOutput = text
    }
    stderr: StdioCollector {
      id: stateStderr
      waitForEnd: true
      onStreamFinished: root._stateError = text
    }
    onExited: function(exitCode) {
      var stdout = String(root._stateOutput || stateStdout.text || "")
      var stderr = String(root._stateError || stateStderr.text || "")
      if (exitCode === 0) root.applyState(stdout)
      else root.lastError = root.elideError(stderr || stdout || "voice-notes state failed")
    }
  }

  Process {
    id: acknowledgeProcess
    running: false
    command: []
  }

  Process {
    id: actionProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: actionStdout
      waitForEnd: true
      onStreamFinished: root._actionOutput = text
    }
    stderr: StdioCollector {
      id: actionStderr
      waitForEnd: true
      onStreamFinished: root._actionError = text
    }
    onExited: function(exitCode) {
      var stdout = String(root._actionOutput || actionStdout.text || "")
      var stderr = String(root._actionError || actionStderr.text || "")
      var kind = root._actionKind
      var actionValue = root._actionValue
      root._actionKind = ""
      root._actionValue = ""
      if (exitCode === 3 && kind === "binding") {
        root.lastError = ""
        root.bindingConflict(actionValue,
          root.elideError(stderr || stdout || "This keybinding is already occupied."))
        return
      }
      if (exitCode !== 0) {
        root.lastError = root.elideError(stderr || stdout || "voice-notes action failed")
        if (kind === "binding") root.bindingApplied(false)
        if (kind === "pick-target") root.targetPickerFinished()
        return
      }
      root.lastError = ""
      if (kind === "binding") root.bindingApplied(true)
      if (kind === "pick-target") root.targetPickerFinished()
      Qt.callLater(root.refresh)
    }
  }
}

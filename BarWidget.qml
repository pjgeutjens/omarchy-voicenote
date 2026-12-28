import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as VoiceNotesCore
import "VoiceNotesPresentation.js" as Presentation

BarWidget {
  id: root
  moduleName: "pjgeutjens.voicenotes"

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property string phase: Presentation.normalizePhase(VoiceNotesCore.VoiceNotesState.phase)

  function configuredRecentCount() {
    var value = Number(root.setting("recentCount", 5))
    if (!isFinite(value)) value = 5
    return Math.max(1, Math.min(10, Math.round(value)))
  }

  function configuredRecentNotesOpen() {
    return root.setting("recentNotesOpen", true) !== false
  }

  function applySettings() {
    VoiceNotesCore.VoiceNotesState.setRecentCount(root.configuredRecentCount())
  }

  function persistRecentCount(value) {
    var count = Math.max(1, Math.min(10, Math.round(Number(value) || 5)))
    var entry = { id: root.moduleName, recentCount: count }
    for (var key in root.settings) {
      if (key !== "id" && key !== "recentCount") entry[key] = root.settings[key]
    }
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    root.applySettings()
  }

  function persistRecentNotesOpen(value) {
    var entry = { id: root.moduleName, recentNotesOpen: value === true }
    for (var key in root.settings) {
      if (key !== "id" && key !== "recentNotesOpen") entry[key] = root.settings[key]
    }
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    root.injectPanel()
  }

  function injectPanel() {
    var panel = panelLoader.item
    if (!panel) return
    if ("bar" in panel) panel.bar = root.bar
    if ("settings" in panel) panel.settings = root.settings
    if ("anchorItem" in panel) panel.anchorItem = button
    if ("hostWidget" in panel) panel.hostWidget = root
    if ("recentNotesOpen" in panel)
      panel.recentNotesOpen = root.configuredRecentNotesOpen()
  }

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function openTarget() {
    if (root.bar)
      root.bar.run(Util.shellQuote(VoiceNotesCore.VoiceNotesState.voiceNotesCommand)
        + " launch")
  }

  // Compatibility alias for callers of the pre-0.6 IPC surface.
  function openViewer() { root.openTarget() }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: {
    root.applySettings()
    root.injectPanel()
  }
  Component.onCompleted: root.applySettings()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  IpcHandler {
    target: "pjgeutjens.voicenotes"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function refresh() { VoiceNotesCore.VoiceNotesState.refresh() }
    function file() { root.openTarget() }
    function viewer() { root.openTarget() }
    function status(): string {
      return JSON.stringify({
        installed: VoiceNotesCore.VoiceNotesState.installed,
        target: VoiceNotesCore.VoiceNotesState.target,
        lineTemplate: VoiceNotesCore.VoiceNotesState.lineTemplate,
        binding: VoiceNotesCore.VoiceNotesState.binding,
        phase: root.phase,
        recording: VoiceNotesCore.VoiceNotesState.recording,
        processing: VoiceNotesCore.VoiceNotesState.processing,
        ready: VoiceNotesCore.VoiceNotesState.ready,
        checks: VoiceNotesCore.VoiceNotesState.doctorChecks,
        writes: VoiceNotesCore.VoiceNotesState.disclosedWrites,
        recentCount: VoiceNotesCore.VoiceNotesState.recentCount,
        error: VoiceNotesCore.VoiceNotesState.lastError
          || VoiceNotesCore.VoiceNotesState.pipelineError
      })
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Presentation.icon(root.phase)
    tooltipText: Presentation.tooltip(root.phase, VoiceNotesCore.VoiceNotesState.ready)
    active: Presentation.active(root.phase)
    activeColor: {
      var role = Presentation.colorRole(root.phase)
      if (role === "urgent") return root.bar ? root.bar.urgent : Commons.Color.urgent
      if (role === "accent") return Commons.Color.accent
      return root.bar ? root.bar.barForeground : Commons.Color.foreground
    }

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.MiddleButton) VoiceNotesCore.VoiceNotesState.refresh()
      else if (buttonCode === Qt.RightButton) root.openTarget()
      else root.toggle()
    }
  }
}

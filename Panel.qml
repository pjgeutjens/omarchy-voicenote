import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as VoiceNotesCore

Panel {
  id: root
  moduleName: "pjgeutjens.voicenotes"
  ipcTarget: "pjgeutjens.voicenotes"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property bool pickingTarget: false
  property bool restoreTargetCursor: false
  property bool capturingBinding: false
  property bool overrideConfirmOpen: false
  property bool aboutOpen: false
  property bool templateHelpOpen: false
  property bool recentNotesOpen: true
  property string pendingBinding: ""
  property string pendingConflict: ""
  property string captureError: ""
  property bool cursorActive: false
  property string focusSection: "target"
  readonly property var barIdentity: hostWidget || root
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dimForeground: Qt.darker(contentForeground, 1.5)
  readonly property color urgentForeground: bar ? bar.urgent : Commons.Color.urgent
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  function open() { root.controller.show() }
  function close() { root.controller.hide() }
  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function syncEditors() {
    if (!targetField.activeFocus) targetField.text = VoiceNotesCore.VoiceNotesState.target
    if (!templateField.activeFocus)
      templateField.text = VoiceNotesCore.VoiceNotesState.lineTemplate
  }

  function finishEditing() {
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function saveTarget() {
    if (targetField.text.trim() === "") {
      targetField.text = VoiceNotesCore.VoiceNotesState.target
      root.finishEditing()
      return
    }
    if (targetField.text !== VoiceNotesCore.VoiceNotesState.target)
      VoiceNotesCore.VoiceNotesState.setTarget(targetField.text)
    root.finishEditing()
  }

  function saveTemplate() {
    if (templateField.text !== VoiceNotesCore.VoiceNotesState.lineTemplate)
      VoiceNotesCore.VoiceNotesState.setTemplate(templateField.text)
    root.finishEditing()
  }

  function enterCaptureSubmap(name) {
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap(\"" + name + "\")"])
  }

  function startBindingCapture() {
    if (!VoiceNotesCore.VoiceNotesState.installed || VoiceNotesCore.VoiceNotesState.busy) return
    root.captureError = ""
    VoiceNotesCore.VoiceNotesState.lastError = ""
    root.capturingBinding = true
    root.setCursor("binding")
    root.enterCaptureSubmap("voice-notes-shortcut-capture")
    Qt.callLater(function() { bindingRow.forceActiveFocus() })
  }

  function stopBindingCapture() {
    if (!root.capturingBinding) return
    root.capturingBinding = false
    root.captureError = ""
    root.enterCaptureSubmap("reset")
    root.finishEditing()
  }

  function cancelBindingOverride() {
    root.overrideConfirmOpen = false
    root.pendingBinding = ""
    root.pendingConflict = ""
    root.finishEditing()
  }

  function confirmBindingOverride() {
    if (root.pendingBinding === "") return
    if (!VoiceNotesCore.VoiceNotesState.overrideBinding(root.pendingBinding))
      VoiceNotesCore.VoiceNotesState.lastError = "Voice Notes is busy. Try again."
  }

  function clearBinding() {
    if (VoiceNotesCore.VoiceNotesState.binding === "") return
    VoiceNotesCore.VoiceNotesState.clearBinding()
  }

  function activateOverrideChoice() {
    if (overrideConfirm.selectedIndex === 0) root.cancelBindingOverride()
    else root.confirmBindingOverride()
  }

  function modifierOnlyKey(key) {
    return key === Qt.Key_Shift || key === Qt.Key_Control
      || key === Qt.Key_Alt || key === Qt.Key_Meta
      || key === Qt.Key_AltGr || key === Qt.Key_Super_L || key === Qt.Key_Super_R
  }

  function shortcutKeyName(key) {
    if (key >= Qt.Key_A && key <= Qt.Key_Z)
      return String.fromCharCode(65 + key - Qt.Key_A)
    if (key >= Qt.Key_0 && key <= Qt.Key_9)
      return String.fromCharCode(48 + key - Qt.Key_0)
    if (key >= Qt.Key_F1 && key <= Qt.Key_F35)
      return "F" + String(1 + key - Qt.Key_F1)

    switch (key) {
      case Qt.Key_Space: return "SPACE"
      case Qt.Key_Tab: return "TAB"
      case Qt.Key_Backspace: return "BACKSPACE"
      case Qt.Key_Return: return "RETURN"
      case Qt.Key_Enter: return "ENTER"
      case Qt.Key_Insert: return "INSERT"
      case Qt.Key_Delete: return "DELETE"
      case Qt.Key_Home: return "HOME"
      case Qt.Key_End: return "END"
      case Qt.Key_PageUp: return "PAGEUP"
      case Qt.Key_PageDown: return "PAGEDOWN"
      case Qt.Key_Left: return "LEFT"
      case Qt.Key_Right: return "RIGHT"
      case Qt.Key_Up: return "UP"
      case Qt.Key_Down: return "DOWN"
      case Qt.Key_Print: return "PRINT"
      case Qt.Key_Pause: return "PAUSE"
    }
    return ""
  }

  function shortcutFromEvent(event) {
    var key = root.shortcutKeyName(event.key)
    if (key === "") return ""
    var parts = []
    if (event.modifiers & Qt.MetaModifier) parts.push("SUPER")
    if (event.modifiers & Qt.ShiftModifier) parts.push("SHIFT")
    if (event.modifiers & Qt.ControlModifier) parts.push("CTRL")
    if (event.modifiers & Qt.AltModifier) parts.push("ALT")
    parts.push(key)
    return parts.join(" + ")
  }

  function captureShortcut(event) {
    if (!root.capturingBinding || event.isAutoRepeat) return
    event.accepted = true
    if (event.key === Qt.Key_Escape) {
      root.stopBindingCapture()
      return
    }
    if (root.modifierOnlyKey(event.key)) return

    var shortcut = root.shortcutFromEvent(event)
    if (shortcut === "") {
      root.captureError = "That key is not supported yet. Try a function key or a modified key."
      return
    }
    var hasModifier = event.modifiers & (Qt.MetaModifier | Qt.ShiftModifier
      | Qt.ControlModifier | Qt.AltModifier)
    var isFunctionKey = event.key >= Qt.Key_F1 && event.key <= Qt.Key_F35
    if (!hasModifier && !isFunctionKey) {
      root.captureError = "Use a modifier with that key, or choose a function key."
      return
    }

    root.captureError = ""
    if (!VoiceNotesCore.VoiceNotesState.setBinding(shortcut))
      root.captureError = "Voice Notes is busy. Try the keybinding again."
  }

  function openTarget() {
    if (root.hostWidget) root.hostWidget.openTarget()
    root.close()
  }

  function toggleAbout() {
    root.aboutOpen = !root.aboutOpen
    root.setCursor("about")
  }

  function toggleRecentNotes() {
    var next = !root.recentNotesOpen
    if (root.hostWidget && typeof root.hostWidget.persistRecentNotesOpen === "function")
      root.hostWidget.persistRecentNotesOpen(next)
    else root.recentNotesOpen = next
    root.setCursor("recent")
  }

  function pickTarget() {
    if (!targetField.enabled) return
    root.pickingTarget = true
    targetField.text = VoiceNotesCore.VoiceNotesState.target
    if (!VoiceNotesCore.VoiceNotesState.pickTarget()) {
      root.pickingTarget = false
      return
    }
    root.close()
  }

  function setRecentCount(value) {
    if (root.hostWidget) root.hostWidget.persistRecentCount(value)
    else VoiceNotesCore.VoiceNotesState.setRecentCount(value)
  }

  function setCursor(section) {
    root.cursorActive = true
    root.focusSection = section
    Qt.callLater(root.scrollCursorIntoView)
  }

  function cursorItem() {
    if (root.focusSection === "target") return targetField
    if (root.focusSection === "template") return templateField
    if (root.focusSection === "binding") return bindingRow
    if (root.focusSection === "recent") return recentRow
    if (root.focusSection === "open") return openTargetRow
    if (root.focusSection === "about") return aboutShortcut
    return null
  }

  function scrollCursorIntoView() {
    var item = root.cursorItem()
    if (!item || !scrollArea) return
    var flick = scrollArea.contentItem
    if (!flick || flick.contentY === undefined) return
    var margin = Style.space(6)
    var point = item.mapToItem(flick.contentItem || flick, 0, 0)
    var top = point.y
    var bottom = top + (item.height || 0)
    var viewTop = flick.contentY
    var viewBottom = viewTop + flick.height
    var maxY = Math.max(0, (flick.contentHeight || 0) - flick.height)
    if (top < viewTop + margin)
      flick.contentY = Math.max(0, Math.min(maxY, top - margin))
    else if (bottom > viewBottom - margin)
      flick.contentY = Math.max(0, Math.min(maxY, bottom + margin - flick.height))
  }

  function moveCursor(dx, dy) {
    var sections = ["target", "template", "binding", "recent", "open", "about"]
    if (!root.cursorActive) {
      root.setCursor(dy < 0 ? "about" : "target")
      return
    }

    if (dy !== 0) {
      var index = sections.indexOf(root.focusSection)
      if (index < 0) index = 0
      root.setCursor(sections[Math.max(0, Math.min(sections.length - 1, index + dy))])
      return
    }

    if (root.focusSection === "recent" && dx !== 0)
      root.setRecentCount(VoiceNotesCore.VoiceNotesState.recentCount + (dx < 0 ? -1 : 1))
  }

  function activateCursor() {
    if (!root.cursorActive) {
      root.setCursor("target")
      return
    }
    if (root.focusSection === "target") {
      targetField.forceActiveFocus()
      targetField.selectAll()
    } else if (root.focusSection === "template") {
      templateField.forceActiveFocus()
      templateField.selectAll()
    } else if (root.focusSection === "binding") {
      root.startBindingCapture()
    } else if (root.focusSection === "recent") {
      root.toggleRecentNotes()
    } else if (root.focusSection === "open") {
      root.openTarget()
    } else if (root.focusSection === "about") {
      root.toggleAbout()
    }
  }

  onOpenedChanged: {
    VoiceNotesCore.VoiceNotesState.panelOpen = root.opened
    if (root.opened) {
      var returnFromTargetPicker = root.restoreTargetCursor
      root.restoreTargetCursor = false
      root.pickingTarget = false
      root.aboutOpen = false
      root.templateHelpOpen = false
      root.cursorActive = returnFromTargetPicker
      root.focusSection = "target"
      if (scrollArea && scrollArea.contentItem)
        scrollArea.contentItem.contentY = 0
      VoiceNotesCore.VoiceNotesState.refresh()
      VoiceNotesCore.VoiceNotesState.acknowledgePhase()
      root.syncEditors()
      Qt.callLater(function() {
        keyCatcher.forceActiveFocus()
        if (returnFromTargetPicker) root.scrollCursorIntoView()
      })
    } else if (root.capturingBinding) {
      root.stopBindingCapture()
    }
    if (!root.opened && root.overrideConfirmOpen) root.cancelBindingOverride()
  }

  Connections {
    target: VoiceNotesCore.VoiceNotesState
    function onTargetChanged() { root.syncEditors() }
    function onLineTemplateChanged() { root.syncEditors() }
    function onBindingChanged() { root.syncEditors() }
    function onLastErrorChanged() { root.syncEditors() }
    function onTargetPickerFinished() {
      if (!root.pickingTarget) return
      root.restoreTargetCursor = true
      root.open()
    }
    function onPhaseChanged() {
      if (root.opened) VoiceNotesCore.VoiceNotesState.acknowledgePhase()
    }
    function onBindingApplied(success) {
      if (success) {
        root.overrideConfirmOpen = false
        root.pendingBinding = ""
        root.pendingConflict = ""
        if (root.capturingBinding) root.stopBindingCapture()
        else root.finishEditing()
      }
      else if (root.capturingBinding) {
        root.captureError = VoiceNotesCore.VoiceNotesState.lastError !== ""
          ? VoiceNotesCore.VoiceNotesState.lastError
          : "That keybinding could not be applied. Try another one."
        Qt.callLater(function() { bindingRow.forceActiveFocus() })
      }
    }
    function onBindingConflict(shortcut, detail) {
      root.capturingBinding = false
      root.enterCaptureSubmap("reset")
      root.captureError = ""
      root.pendingBinding = shortcut
      root.pendingConflict = String(detail || "").replace(/^voice-notes:\s*/, "")
      root.overrideConfirmOpen = true
      overrideConfirm.selectedIndex = 0
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
  }

  Component {
    id: notesIcon
    Text {
      text: VoiceNotesCore.VoiceNotesState.recording ? "󰕽" : "󱀡"
      color: VoiceNotesCore.VoiceNotesState.recording ? root.urgentForeground : root.contentForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.display
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(480))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: targetField.activeFocus || templateField.activeFocus || root.capturingBinding
      onMoveRequested: function(dx, dy) {
        if (root.overrideConfirmOpen) {
          if (dx !== 0) overrideConfirm.selectedIndex = overrideConfirm.selectedIndex === 0 ? 1 : 0
        } else root.moveCursor(dx, dy)
      }
      onActivateRequested: {
        if (root.overrideConfirmOpen) root.activateOverrideChoice()
        else root.activateCursor()
      }
      onCloseRequested: {
        if (root.overrideConfirmOpen) root.cancelBindingOverride()
        else root.close()
      }
      onDeleteRequested: {
        if (!root.overrideConfirmOpen && root.focusSection === "binding")
          root.clearBinding()
      }
      onTabRequested: function(direction) {
        if (root.overrideConfirmOpen)
          overrideConfirm.selectedIndex = overrideConfirm.selectedIndex === 0 ? 1 : 0
        else root.switchPanel(direction)
      }
      onTextKey: function(text) {
        if (root.overrideConfirmOpen) return
        if (text === "o" || text === "O") root.openTarget()
        else if (text === "r" || text === "R") VoiceNotesCore.VoiceNotesState.refresh()
        else if (text === "t" || text === "T") {
          root.setCursor("target")
          targetField.forceActiveFocus()
          targetField.selectAll()
        } else if (text === "p" || text === "P") {
          root.setCursor("template")
          templateField.forceActiveFocus()
          templateField.selectAll()
        } else if (text === "b" || text === "B") {
          root.setCursor("binding")
          root.startBindingCapture()
        } else if (text === "?") {
          root.toggleAbout()
        }
      }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height
          ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: panelColumn.implicitHeight > scrollArea.height
        }

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(12)

        PanelHero {
          width: parent.width
          iconComponent: notesIcon
          title: "Voice Notes"
          meta: VoiceNotesCore.VoiceNotesState.markupSafeText(
            VoiceNotesCore.VoiceNotesState.processing
            ? "Transcribing and appending the last note"
            : (!VoiceNotesCore.VoiceNotesState.ready
              ? "Setup needs attention"
              : (VoiceNotesCore.VoiceNotesState.binding !== ""
            ? (VoiceNotesCore.VoiceNotesState.bindingOverride
              ? VoiceNotesCore.VoiceNotesState.binding + " temporarily overrides another keybinding"
              : VoiceNotesCore.VoiceNotesState.binding + " records into the active inbox")
            : "Choose a recording keybinding")))
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
        }

        Text {
          visible: root.captureError !== ""
            || VoiceNotesCore.VoiceNotesState.lastError !== ""
            || VoiceNotesCore.VoiceNotesState.pipelineError !== ""
          width: parent.width
          text: root.captureError !== "" ? root.captureError
            : (VoiceNotesCore.VoiceNotesState.lastError !== ""
              ? VoiceNotesCore.VoiceNotesState.lastError
              : VoiceNotesCore.VoiceNotesState.pipelineError)
          textFormat: Text.PlainText
          color: root.urgentForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        BorderSurface {
          width: parent.width
          visible: VoiceNotesCore.VoiceNotesState.initialized
            && !VoiceNotesCore.VoiceNotesState.ready
          implicitHeight: setupWarningColumn.implicitHeight + Style.space(20)
          color: Util.alpha(root.urgentForeground, 0.08)
          borderSpec: Border.flat(root.urgentForeground, Style.normalBorderWidth)
          radius: Style.cornerRadius

          Column {
            id: setupWarningColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            spacing: Style.space(5)

            Text {
              width: parent.width
              text: "SETUP REQUIRED"
              textFormat: Text.PlainText
              color: root.urgentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Repeater {
              model: VoiceNotesCore.VoiceNotesState.blockingFailures

              delegate: Text {
                required property var modelData
                width: setupWarningColumn.width
                text: "• " + modelData.label + " — " + modelData.detail
                textFormat: Text.PlainText
                color: root.urgentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WordWrap
              }
            }
          }
        }

        PanelSectionHeader {
          text: "TARGET FILE"
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
        }

        TextField {
          id: targetField
          width: parent.width
          text: VoiceNotesCore.VoiceNotesState.target
          placeholderText: "~/notes/inbox.md"
          foreground: root.contentForeground
          font.family: root.contentFontFamily
          enabled: VoiceNotesCore.VoiceNotesState.installed && !VoiceNotesCore.VoiceNotesState.busy
          hasCursor: root.cursorActive && root.focusSection === "target" && !activeFocus
          onHoveredChanged: if (hovered && !activeFocus) root.setCursor("target")
          onEditingFinished: {
            if (!root.pickingTarget) root.saveTarget()
          }
          Keys.onPressed: function(event) {
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                && (event.modifiers & Qt.ShiftModifier)) {
              event.accepted = true
              root.pickTarget()
            }
          }
          Keys.onEscapePressed: {
            text = VoiceNotesCore.VoiceNotesState.target
            root.finishEditing()
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(4)

          PanelSectionHeader {
            text: "LINE TEMPLATE"
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
          }

          PanelActionButton {
            anchors.verticalCenter: parent.verticalCenter
            iconText: "?"
            foreground: root.dimForeground
            fontFamily: root.contentFontFamily
            fontSize: Style.font.caption
            size: Style.space(18)
            hasCursor: root.templateHelpOpen
            onClicked: root.templateHelpOpen = !root.templateHelpOpen
          }
        }

        TextField {
          id: templateField
          width: parent.width
          text: VoiceNotesCore.VoiceNotesState.lineTemplate
          placeholderText: "- [ ] {text}"
          foreground: root.contentForeground
          font.family: root.contentFontFamily
          enabled: VoiceNotesCore.VoiceNotesState.installed && !VoiceNotesCore.VoiceNotesState.busy
          hasCursor: root.cursorActive && root.focusSection === "template" && !activeFocus
          onHoveredChanged: if (hovered && !activeFocus) root.setCursor("template")
          onEditingFinished: root.saveTemplate()
          Keys.onEscapePressed: {
            text = VoiceNotesCore.VoiceNotesState.lineTemplate
            root.finishEditing()
          }
        }

        BorderSurface {
          width: parent.width
          visible: root.templateHelpOpen
          implicitHeight: templateHelpText.implicitHeight + Style.space(20)
          color: Util.alpha(root.contentForeground, 0.04)
          borderSpec: Border.flat(root.dimForeground, Style.normalBorderWidth)
          radius: Style.cornerRadius

          Text {
            id: templateHelpText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            text: "{text} is required.\n"
              + "{date} → %Y-%m-%d\n"
              + "{datetime} → %Y-%m-%d %H:%M\n"
              + "Custom → {datetime:%H%M}\n"
              + "Invalid timestamps are omitted."
            textFormat: Text.PlainText
            color: root.dimForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
        }

        PanelSectionHeader {
          text: "RECORDING KEYBINDING"
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
        }

        CursorSurface {
          id: bindingRow
          width: parent.width
          foreground: root.contentForeground
          enabled: VoiceNotesCore.VoiceNotesState.installed && !VoiceNotesCore.VoiceNotesState.busy
          hasCursor: root.cursorActive && root.focusSection === "binding"
          current: root.capturingBinding
          implicitHeight: Math.max(bindingContents.implicitHeight, bindingActions.implicitHeight)
            + Style.space(20)
          focus: root.capturingBinding
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) { root.captureShortcut(event) }

          Row {
            id: bindingContents
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.right: bindingActions.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Repeater {
              model: root.capturingBinding
                ? ["Press keybinding…"]
                : (VoiceNotesCore.VoiceNotesState.binding !== ""
                  ? VoiceNotesCore.VoiceNotesState.binding.split(/\s*\+\s*/)
                  : ["Not set"])

              delegate: Rectangle {
                required property string modelData
                implicitWidth: bindingKeyLabel.implicitWidth + Style.space(16)
                implicitHeight: bindingKeyLabel.implicitHeight + Style.space(8)
                radius: Style.cornerRadius
                color: "transparent"
                border.width: 1
                border.color: root.dimForeground

                Text {
                  id: bindingKeyLabel
                  anchors.centerIn: parent
                  text: modelData
                  textFormat: Text.PlainText
                  color: root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }

          Row {
            id: bindingActions
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)
            z: 2

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: root.capturingBinding ? "Esc cancels"
                : (VoiceNotesCore.VoiceNotesState.bindingOverride ? "Override active" : "Change")
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Button {
              visible: !root.capturingBinding
                && VoiceNotesCore.VoiceNotesState.binding !== ""
              text: "Clear"
              tooltipText: "Clear recording keybinding"
              bordered: true
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(2)
              onClicked: root.clearBinding()
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.setCursor("binding")
            onClicked: {
              if (root.capturingBinding) root.stopBindingCapture()
              else root.startBindingCapture()
            }
          }
        }

        CursorSurface {
          id: recentRow
          width: parent.width
          implicitHeight: Math.max(recentHeader.implicitHeight, recentControls.implicitHeight)
          foreground: root.contentForeground
          hasCursor: root.cursorActive && root.focusSection === "recent"

          PanelSectionHeader {
            id: recentHeader
            text: "RECENT NOTES"
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Row {
            id: recentControls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            PanelActionButton {
              iconText: root.recentNotesOpen ? "▾" : "▸"
              tooltipText: root.recentNotesOpen ? "Hide recent notes" : "Show recent notes"
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.toggleRecentNotes()
              onHovered: function(isHovered) { if (isHovered) root.setCursor("recent") }
            }

            PanelActionButton {
              iconText: "−"
              tooltipText: "Show fewer notes"
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              enabled: VoiceNotesCore.VoiceNotesState.recentCount > 1
              onClicked: root.setRecentCount(VoiceNotesCore.VoiceNotesState.recentCount - 1)
              onHovered: function(isHovered) { if (isHovered) root.setCursor("recent") }
            }

            Text {
              width: Style.space(24)
              text: String(VoiceNotesCore.VoiceNotesState.recentCount)
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              anchors.verticalCenter: parent.verticalCenter
            }

            PanelActionButton {
              iconText: "+"
              tooltipText: "Show more notes"
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              enabled: VoiceNotesCore.VoiceNotesState.recentCount < 10
              onClicked: root.setRecentCount(VoiceNotesCore.VoiceNotesState.recentCount + 1)
              onHovered: function(isHovered) { if (isHovered) root.setCursor("recent") }
            }
          }
        }

        Text {
          visible: root.recentNotesOpen
            && VoiceNotesCore.VoiceNotesState.initialized
            && VoiceNotesCore.VoiceNotesState.recentNotes.length === 0
          width: parent.width
          text: "No notes yet"
          textFormat: Text.PlainText
          color: root.dimForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          horizontalAlignment: Text.AlignHCenter
        }

        ListView {
          id: recentNotesList
          width: parent.width
          height: Math.min(contentHeight, Style.space(160))
          visible: root.recentNotesOpen
            && VoiceNotesCore.VoiceNotesState.recentNotes.length > 0
          spacing: Style.space(12)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          reuseItems: true

          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: VoiceNotesCore.VoiceNotesState.recentNotes

          delegate: Text {
            required property string modelData
            required property int index
            width: ListView.view.width
            text: modelData
            textFormat: Text.PlainText
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }
        }

        CursorSurface {
          id: openTargetRow
          width: parent.width
          implicitHeight: openTargetLabel.implicitHeight + Style.space(18)
          foreground: root.contentForeground
          hasCursor: root.cursorActive && root.focusSection === "open"

          Text {
            id: openTargetLabel
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            text: "Open target file"
            textFormat: Text.PlainText
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            text: "↗"
            textFormat: Text.PlainText
            color: root.dimForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.title
          }

          MouseArea {
            id: openTargetMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.setCursor("open")
            onClicked: root.openTarget()
          }
        }

        BorderSurface {
          width: parent.width
          visible: root.aboutOpen
          implicitHeight: aboutColumn.implicitHeight + Style.space(20)
          color: Util.alpha(root.contentForeground, 0.04)
          borderSpec: Border.flat(root.dimForeground, Style.normalBorderWidth)
          radius: Style.cornerRadius

          Column {
            id: aboutColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            spacing: Style.space(7)

            Text {
              width: parent.width
              text: "Editor: uses your Omarchy default. Neovim runs through the bundled live-edit adapter to show updates as they happen; your Neovim configuration is untouched."
              textFormat: Text.PlainText
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              text: "Recordings: append to the selected target. Private state, temporary recordings, and recoverable failures stay under ~/.local/state/voice-notes."
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              text: "Keybinding setup: creates one Voice Notes binding file and adds one loader line to Hyprland. Other keybindings are preserved; both additions can be removed."
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              text: "No packages, privileges, secrets, network requests, persistent daemon, or changes to Voxtype configuration."
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }
          }
        }

        Text {
          id: contextualFooter
          width: parent.width
          visible: targetField.activeFocus || templateField.activeFocus
            || root.capturingBinding
          text: targetField.activeFocus
            ? "Enter save · Shift+Enter browse · Esc cancel"
            : (templateField.activeFocus
              ? "Enter save · Esc cancel"
              : "Press keybinding · Esc cancel")
          textFormat: Text.PlainText
          color: root.dimForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
        }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !contextualFooter.visible
            spacing: Style.space(3)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "J/K navigate · O open · T target · P template · B bind"
                + (root.cursorActive && root.focusSection === "binding"
                  && VoiceNotesCore.VoiceNotesState.binding !== ""
                  ? " · X clear" : "")
                + " ·"
              textFormat: Text.PlainText
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }

            CursorSurface {
              id: aboutShortcut
              implicitWidth: aboutShortcutText.implicitWidth + Style.space(8)
              implicitHeight: aboutShortcutText.implicitHeight + Style.space(4)
              foreground: root.contentForeground
              hasCursor: root.cursorActive && root.focusSection === "about"

              Text {
                id: aboutShortcutText
                anchors.centerIn: parent
                text: "? about"
                textFormat: Text.PlainText
                color: root.aboutOpen ? root.contentForeground : root.dimForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.setCursor("about")
                onClicked: root.toggleAbout()
              }
            }
          }
        }
      }

      ConfirmDialog {
        id: overrideConfirm
        anchors.fill: parent
        opened: root.overrideConfirmOpen
        z: 20
        message: VoiceNotesCore.VoiceNotesState.markupSafeText(
          root.pendingBinding + " is already occupied.\n\n"
          + root.pendingConflict
          + "\n\nOverride it while Voice Notes uses this keybinding? Its original configuration stays untouched and returns when you change the keybinding.")
        cancelText: "Cancel"
        confirmText: "Override"
        background: bar ? bar.background : Commons.Color.background
        foreground: root.contentForeground
        fontFamily: root.contentFontFamily
        onCanceled: root.cancelBindingOverride()
        onConfirmed: root.confirmBindingOverride()
      }
    }
  }
}

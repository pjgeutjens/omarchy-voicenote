# Voice Notes for Omarchy

## Goal

Provide a general-purpose voice-note inbox for Omarchy. Voice capture writes to
a user-selected file, while a small Omarchy plugin makes the current setup and
recent notes visible. Herdr may integrate with it later, but is not a v1
dependency.

## V1 controls

- Show and set the target file.
- Show the last configurable number of notes.
- Open the target in the user's configured Omarchy editor; add the bundled
  `live-edit` adapter only when Neovim is selected.
- Show and set a line template containing `{text}`, with optional date tokens.
- Show and safely change the Hyprland push-to-talk recording keybinding.

The plugin remains a thin UI over its bundled `voice-notes` CLI. Capture,
configuration, file access, editor dispatch, and Neovim reconciliation stay in the CLI/core
layer. QML and generated keybindings invoke the helper inside the plugin folder,
so a normal `omarchy plugin add` is a complete installation without hooks.

## Omarchy CLI-output constraint

Do not pass raw CLI-derived strings directly into the plugin UI.

The recent ExpressVPN plugin fix established the relevant boundary:

- `Process` and `StdioCollector` can collect CLI output.
- Plugin-owned `Text` elements can explicitly use `textFormat: Text.PlainText`.
- Some shared Omarchy components, including shared hero/meta and tooltip sinks,
  control their own text rendering. A plugin cannot force those sinks to render
  plain text, so command output that resembles markup can be interpreted rather
  than displayed literally.

Preempt this in the voice-notes plugin:

- Render recent notes only in plugin-owned plain-text elements.
- Treat note text, target paths, line templates, and CLI error text as untrusted display
  strings.
- Sanitize values before sending them to any shared Omarchy component. At minimum,
  remove control characters and neutralize `&`, `<`, and `>` as the ExpressVPN
  plugin does.
- Never place raw note content in a shared hero/meta field or tooltip.
- Keep action results as structured state where practical; do not make the panel
  parse arbitrary human-formatted CLI output.

This is a display-boundary requirement, not a limitation on invoking the CLI.

## Current interaction contract

- `F9` retains normal cursor dictation.
- The user-selected recording keybinding records a note to the selected target.
- `voice-notes open` opens the target in the configured Omarchy editor.
- Neovim controls its appearance, layout, modes, navigation, editing, and closing.
- `live-edit` adds only safe external-append reconciliation.

## First implementation

The local v1 source now lives in this repository:

- `VoiceNotesState.qml` provides the structured CLI adapter and polling state.
- `BarWidget.qml` provides the bar entry, IPC surface, and editor launcher.
- `Panel.qml` provides target/line-template controls and the recent-note preview.
- `bin/voice-notes` owns file-backed state and JSON output for the plugin.
- `bin/live-edit` and `share/live-edit/plugin/live-edit.lua` provide the
  process-local Neovim adapter.
- `bin/install-cli` and `bin/uninstall-cli` optionally expose the bundled helpers
  under `~/.local/bin`, with collision backups and ownership-aware removal.

The plugin-only installation preserves existing Voxtype and Hyprland
configuration and does not create global command links. Voice Notes owns a
private capture-to-append pipeline, so it does not require a Voxtype profile or
global file-output setting. Hyprland integration is added only after the user
explicitly chooses a keybinding in the panel.

## Planned insertion point

Support inserting notes at a stable marker in an existing file instead of only
appending to its end. Use a literal marker such as:

```md
<!-- voice-notes:insert -->
```

Notes are inserted immediately before the marker. Moving the marker moves the
insertion point without storing a fragile line number. The safe contract is:

- The user explicitly chooses append mode or marker mode.
- A missing or duplicated marker is an error; never silently fall back to a
  different location.
- The file update is atomic and serialized against simultaneous captures.
- Neovim can provide a command to place or move the marker at the cursor.
- `live-edit` must learn to reconcile this known insertion shape while
  preserving unsaved edits before marker mode is enabled in the panel.

Voice Notes now owns the serialized append after Voxtype completes a private
capture, so marker insertion can extend that finalization step without changing
Voxtype configuration.

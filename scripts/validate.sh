#!/usr/bin/env bash
set -euo pipefail

plugin_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

omarchy plugin validate "$plugin_dir"
qmllint -I "$OMARCHY_PATH/shell" \
  "$plugin_dir/VoiceNotesState.qml" \
  "$plugin_dir/BarWidget.qml" \
  "$plugin_dir/Panel.qml"
for helper in voice-notes live-edit install-cli uninstall-cli; do
  bash -n "$plugin_dir/bin/$helper"
done
"$plugin_dir/scripts/test-voice-notes-binding.sh"
"$plugin_dir/scripts/test-voice-notes-pipeline.sh"
"$plugin_dir/scripts/test-live-edit.sh"
"$plugin_dir/scripts/test-editor-launch.sh"
"$plugin_dir/scripts/test-cli-install.sh"

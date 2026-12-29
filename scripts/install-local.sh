#!/usr/bin/env bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
plugin_id=pjgeutjens.voicenotes
plugin_dir="$HOME/.config/omarchy/plugins/$plugin_id"
install_cli=0
replace_cli=0

usage() {
  printf 'Usage: %s [--cli] [--replace-cli]\n' "${0##*/}"
}

while (( $# > 0 )); do
  case $1 in
    --cli) install_cli=1 ;;
    --replace-cli) install_cli=1; replace_cli=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

"$source_dir/scripts/validate.sh"

mkdir -p "$plugin_dir"
for file in manifest.json qmldir VoiceNotesState.qml VoiceNotesPhase.js VoiceNotesPresentation.js VoiceNotesText.js \
  BarWidget.qml Panel.qml README.md; do
  install -m644 "$source_dir/$file" "$plugin_dir/$file"
done
install -Dm644 "$source_dir/bin/voice_notes_files.py" "$plugin_dir/bin/voice_notes_files.py"
for file in voice-notes live-edit install-cli uninstall-cli; do
  install -Dm755 "$source_dir/bin/$file" "$plugin_dir/bin/$file"
done
install -Dm644 "$source_dir/share/live-edit/plugin/live-edit.lua" \
  "$plugin_dir/share/live-edit/plugin/live-edit.lua"

"$plugin_dir/bin/voice-notes" init >/dev/null
omarchy plugin validate "$plugin_dir"
omarchy-shell shell rescanPlugins >/dev/null

if ! omarchy plugin list --json | jq -e --arg id "$plugin_id" \
  'any(.[]; .id == $id and .enabled == true)' >/dev/null; then
  omarchy plugin enable "$plugin_id" --section right
  omarchy-shell shell rescanPlugins >/dev/null
fi

if ((install_cli)); then
  cli_args=()
  ((replace_cli)) && cli_args+=(--replace)
  "$plugin_dir/bin/install-cli" "${cli_args[@]}"
fi

printf 'Installed and enabled %s\n' "$plugin_id"
printf 'The plugin runs its bundled helpers directly; terminal command links are optional.\n'
printf 'Voice Notes did not modify Voxtype or Hyprland configuration.\n'
printf 'Choosing a keybinding in the panel explicitly installs its managed Hyprland integration.\n'

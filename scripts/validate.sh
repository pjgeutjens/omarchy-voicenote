#!/usr/bin/env bash
set -euo pipefail

plugin_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ -v QML_TEST_RUNNER ]]; then
  qml_test_runner=$QML_TEST_RUNNER
else
  qml_test_runner=/usr/lib/qt6/bin/qmltestrunner
  [[ -x $qml_test_runner ]] || qml_test_runner=$(command -v qmltestrunner || true)
fi
if [[ -z $qml_test_runner || ! -x $qml_test_runner ]]; then
  printf 'validate: qmltestrunner is required; install the qt6-declarative package or set QML_TEST_RUNNER\n' >&2
  exit 1
fi

omarchy plugin validate "$plugin_dir"
qmllint -I "$OMARCHY_PATH/shell" \
  "$plugin_dir/VoiceNotesState.qml" \
  "$plugin_dir/BarWidget.qml" \
  "$plugin_dir/Panel.qml"
(
  cd "$plugin_dir"
  env -u QT_QPA_PLATFORMTHEME QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    "$qml_test_runner" -input tests/tst_voice_notes_presentation.qml
)
for helper in voice-notes live-edit install-cli uninstall-cli; do
  bash -n "$plugin_dir/bin/$helper"
done
"$plugin_dir/tests/test-voice-notes-binding.sh"
"$plugin_dir/tests/test-voice-notes-pipeline.sh"
"$plugin_dir/tests/test-voice-notes-cli.sh"
"$plugin_dir/tests/test-live-edit.sh"
"$plugin_dir/tests/test-editor-launch.sh"
"$plugin_dir/tests/test-cli-install.sh"

python3 -m unittest discover -s "$plugin_dir/tests" -p "test_file_security.py"

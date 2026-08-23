#!/usr/bin/env bash
set -euo pipefail

# Verify optional command links, collision handling, backup, and restoration.

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_home="$test_root/home"
test_state="$test_root/state"
test_cli="$test_root/bin"
fake_bin="$test_root/fake-bin"
plugin_dir="$test_home/.config/omarchy/plugins/io.github.pjgeutjens.voicenotes"
mkdir -p "$plugin_dir/bin" "$plugin_dir/share/live-edit/plugin" "$test_cli" "$fake_bin"

for helper in voice-notes live-edit install-cli uninstall-cli; do
  cp -- "$repo_dir/bin/$helper" "$plugin_dir/bin/$helper"
done
cp -- "$repo_dir/share/live-edit/plugin/live-edit.lua" \
  "$plugin_dir/share/live-edit/plugin/live-edit.lua"
chmod +x "$plugin_dir/bin/"*

HOME="$test_home" XDG_STATE_HOME="$test_state" \
  "$plugin_dir/bin/voice-notes" init
HOME="$test_home" "$plugin_dir/bin/live-edit" --help >/dev/null

HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
  "$plugin_dir/bin/install-cli" >/dev/null
[[ -L $test_cli/voice-notes && -L $test_cli/live-edit ]]
[[ $(realpath -- "$test_cli/voice-notes") == "$plugin_dir/bin/voice-notes" ]]
[[ $(realpath -- "$test_cli/live-edit") == "$plugin_dir/bin/live-edit" ]]
HOME="$test_home" XDG_STATE_HOME="$test_state" PATH="$test_cli:$PATH" \
  voice-notes --help >/dev/null
HOME="$test_home" PATH="$test_cli:$PATH" live-edit --help >/dev/null

cat > "$fake_bin/nvim" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$LIVE_EDIT_PLUGIN" > "$LIVE_EDIT_TEST_RESULT"
EOF
chmod +x "$fake_bin/nvim"
LIVE_EDIT_TEST_RESULT="$test_root/live-edit-plugin" HOME="$test_home" \
  PATH="$fake_bin:$test_cli:$PATH" live-edit "$test_root/inbox.md"
[[ $(<"$test_root/live-edit-plugin") \
  == "$plugin_dir/share/live-edit/plugin/live-edit.lua" ]]

HOME="$test_home" XDG_STATE_HOME="$test_state" PATH="$fake_bin:$test_cli:$PATH" \
  voice-notes target "$test_root/inbox.md" >/dev/null
LIVE_EDIT_TEST_RESULT="$test_root/voice-notes-open-plugin" HOME="$test_home" \
  XDG_STATE_HOME="$test_state" PATH="$fake_bin:$test_cli:$PATH" voice-notes open
[[ $(<"$test_root/voice-notes-open-plugin") \
  == "$plugin_dir/share/live-edit/plugin/live-edit.lua" ]]

HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
  "$plugin_dir/bin/uninstall-cli" >/dev/null
[[ ! -e $test_cli/voice-notes && ! -L $test_cli/voice-notes ]]
[[ ! -e $test_cli/live-edit && ! -L $test_cli/live-edit ]]

grep -Fq 'voiceNotesCommand: pluginRoot + "/bin/voice-notes"' "$repo_dir/VoiceNotesState.qml"
! grep -Fq '["voice-notes"' "$repo_dir/VoiceNotesState.qml"

printf 'existing command\n' > "$test_cli/voice-notes"
if HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
    "$plugin_dir/bin/install-cli" >/dev/null 2>&1; then
  printf 'expected non-interactive command collision to fail\n' >&2
  exit 1
fi
[[ $(<"$test_cli/voice-notes") == 'existing command' ]]
[[ ! -e $test_cli/live-edit && ! -L $test_cli/live-edit ]]

HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
  "$plugin_dir/bin/install-cli" --replace >/dev/null
[[ -L $test_cli/voice-notes && -L $test_cli/live-edit ]]
backup=$(<"$test_state/voice-notes/cli-links/voice-notes.backup")
[[ -f $backup && $(<"$backup") == 'existing command' ]]

# Reinstalling a manually removed owned link must not orphan its pending backup.
rm -- "$test_cli/voice-notes"
HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
  "$plugin_dir/bin/install-cli" >/dev/null
[[ -L $test_cli/voice-notes ]]
[[ $(<"$test_state/voice-notes/cli-links/voice-notes.backup") == "$backup" ]]

HOME="$test_home" XDG_STATE_HOME="$test_state" VOICE_NOTES_CLI_DIR="$test_cli" \
  "$plugin_dir/bin/uninstall-cli" >/dev/null
[[ -f $test_cli/voice-notes && ! -L $test_cli/voice-notes ]]
[[ $(<"$test_cli/voice-notes") == 'existing command' ]]
[[ ! -e $test_cli/live-edit && ! -L $test_cli/live-edit ]]

printf 'CLI install tests passed\n'

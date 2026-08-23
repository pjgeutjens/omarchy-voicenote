#!/usr/bin/env bash
set -euo pipefail

# Verify editor dispatch without opening real desktop applications.

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_home="$test_root/home"
test_bin="$test_root/bin"
test_state="$test_root/state"
call_file="$test_root/call"
mkdir -p "$test_home/notes" "$test_bin"

cat > "$test_bin/omarchy-default-editor" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${VOICE_NOTES_TEST_EDITOR:-nvim}"
EOF
chmod +x "$test_bin/omarchy-default-editor"

for command_name in omarchy-launch-editor omarchy-launch-or-focus-tui nvim code omawrite; do
  cat > "$test_bin/$command_name" <<'EOF'
#!/usr/bin/env bash
{
  printf '%s\n' "${0##*/}"
  printf '%s\n' "$@"
} > "${VOICE_NOTES_TEST_CALL:?}"
EOF
  chmod +x "$test_bin/$command_name"
done

run_notes() {
  HOME="$test_home" XDG_STATE_HOME="$test_state" PATH="$test_bin:$PATH" \
    VOICE_NOTES_TEST_CALL="$call_file" \
    VOICE_NOTES_TEST_EDITOR="${VOICE_NOTES_TEST_EDITOR:-nvim}" \
    "$repo_dir/bin/voice-notes" "$@"
}

target="$test_home/notes/project inbox.md"
run_notes target "$target" >/dev/null

VOICE_NOTES_TEST_EDITOR=nvim run_notes open
mapfile -t call < "$call_file"
[[ ${call[0]} == nvim ]]
[[ ${call[1]} == --cmd ]]
[[ ${call[3]} == -- ]]
[[ ${call[4]} == "$target" ]]

VOICE_NOTES_TEST_EDITOR=code run_notes open
mapfile -t call < "$call_file"
[[ ${call[0]} == omarchy-launch-editor ]]
[[ ${call[1]} == --inline ]]
[[ ${call[2]} == "$target" ]]

run_notes open live-edit
mapfile -t call < "$call_file"
[[ ${call[0]} == nvim ]]
[[ ${call[4]} == "$target" ]]

run_notes open omawrite
mapfile -t call < "$call_file"
[[ ${call[0]} == omawrite ]]
[[ ${call[1]} == "$target" ]]

VOICE_NOTES_TEST_EDITOR=nvim run_notes launch
mapfile -t call < "$call_file"
[[ ${call[0]} == omarchy-launch-or-focus-tui ]]
[[ ${call[1]} == --app-id=voice-notes ]]
[[ ${call[2]} == "$repo_dir/bin/live-edit" ]]
[[ ${call[3]} == "$target" ]]

VOICE_NOTES_TEST_EDITOR=code run_notes launch
mapfile -t call < "$call_file"
[[ ${call[0]} == omarchy-launch-editor ]]
[[ ${call[1]} == "$target" ]]

VOICE_NOTES_TEST_EDITOR=missing-editor run_notes launch
mapfile -t call < "$call_file"
[[ ${call[0]} == omarchy-launch-or-focus-tui ]]
[[ ${call[2]} == "$repo_dir/bin/live-edit" ]]

printf 'Voice Notes editor-launch tests passed\n'

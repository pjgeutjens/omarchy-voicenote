#!/usr/bin/env bash
set -euo pipefail

# Verify the direct, non-recording voice-notes command surface.

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_home="$test_root/home"
test_bin="$test_root/bin"
test_state="$test_root/state"
call_file="$test_root/editor-call"
mkdir -p "$test_home/notes" "$test_home/.config/hypr" "$test_bin"

cat > "$test_bin/omarchy-file-select" <<'EOF'
#!/usr/bin/env bash
status=${VOICE_NOTES_TEST_PICK_STATUS:-0}
((status == 0)) || exit "$status"
printf '%s\n' "${VOICE_NOTES_TEST_PICK:-}"
EOF

cat > "$test_bin/nvim" <<'EOF'
#!/usr/bin/env bash
{
  printf '%s\n' "${0##*/}"
  printf '%s\n' "$@"
} > "${VOICE_NOTES_TEST_CALL:?}"
EOF
chmod +x "$test_bin/omarchy-file-select" "$test_bin/nvim"

run_notes() {
  HOME="$test_home" XDG_STATE_HOME="$test_state" PATH="$test_bin:$PATH" \
    VOICE_NOTES_TEST_CALL="$call_file" \
    VOICE_NOTES_TEST_PICK="${VOICE_NOTES_TEST_PICK:-}" \
    VOICE_NOTES_TEST_PICK_STATUS="${VOICE_NOTES_TEST_PICK_STATUS:-0}" \
    "$repo_dir/bin/voice-notes" "$@"
}

run_notes --help >/dev/null
run_notes init > "$test_root/init-output"
grep -Fq 'Target:' "$test_root/init-output"
grep -Fq 'Line template:' "$test_root/init-output"
run_notes show > "$test_root/show-output"
grep -Fq 'Recording keybinding:' "$test_root/show-output"

target="$test_home/notes/inbox.md"
run_notes target "$target" >/dev/null
[[ $(run_notes target) == "$target" ]]
printf 'one\ntwo\nthree\nfour\n' > "$target"
printf 'three\nfour\n' > "$test_root/expected-recent"
run_notes recent 2 > "$test_root/actual-recent"
cmp -s "$test_root/expected-recent" "$test_root/actual-recent"

# Existing special files are never accepted as append targets.
fifo_target="$test_home/notes/not-a-regular-file"
mkfifo "$fifo_target"
if run_notes target "$fifo_target" >/dev/null 2>&1; then
  printf 'expected FIFO target to be rejected\n' >&2
  exit 1
fi
[[ $(run_notes target) == "$target" ]]
rm -- "$fifo_target"

# Recent-note output is bounded before it reaches state JSON and QML.
head -c 200000 /dev/zero | tr '\0' x > "$target"
printf '\n' >> "$target"
run_notes recent 1 > "$test_root/large-recent"
(( $(wc -c < "$test_root/large-recent") < 5000 ))
grep -Fq 'exceeds preview limit' "$test_root/large-recent"
run_notes state 1 > "$test_root/large-state"
(( $(wc -c < "$test_root/large-state") < 20000 ))
[[ $(jq -r '.recent | length' "$test_root/large-state") == 1 ]]

run_notes prefix '* ' >/dev/null
[[ $(run_notes prefix) == '* ' ]]
[[ $(run_notes template) == '* {text}' ]]
printf 'alpha\n\nbeta\n' > "$test_root/transcription"
printf '* alpha\n\n* beta\n' > "$test_root/expected-format"
run_notes format < "$test_root/transcription" > "$test_root/actual-format"
cmp -s "$test_root/expected-format" "$test_root/actual-format"

picked="$test_home/notes/picked file.md"
VOICE_NOTES_TEST_PICK="$picked" run_notes pick-target >/dev/null
[[ $(run_notes target) == "$picked" ]]
VOICE_NOTES_TEST_PICK_STATUS=1 run_notes pick-target
[[ $(run_notes target) == "$picked" ]]
if VOICE_NOTES_TEST_PICK_STATUS=2 run_notes pick-target >/dev/null 2>&1; then
  printf 'expected file-selector failure to fail\n' >&2
  exit 1
fi

run_notes open-bindings
mapfile -t editor_call < "$call_file"
[[ ${editor_call[0]} == nvim ]]
[[ ${editor_call[1]} == "$test_home/.config/hypr/voice-notes-bindings.lua" ]]
grep -Fxq -- '-- Managed by Voice Notes. Change this through the Omarchy widget.' \
  "$test_home/.config/hypr/voice-notes-bindings.lua"

if run_notes unknown-command >/dev/null 2>&1; then
  printf 'expected an unknown command to fail\n' >&2
  exit 1
fi

printf 'Voice Notes CLI command tests passed\n'

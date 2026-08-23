#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
notes_binary=${VOICE_NOTES_BINARY:-"$repo_dir/bin/voice-notes"}
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_home="$test_root/home"
test_bin="$test_root/bin"
test_runtime="$test_root/runtime"
test_state="$test_root/state"
mkdir -p "$test_home/.config/hypr" "$test_home/.config/voxtype" \
  "$test_home/notes" "$test_bin" "$test_runtime/voxtype"

printf '%s\n' '-- existing user bindings' > "$test_home/.config/hypr/bindings.lua"
cat > "$test_home/.config/voxtype/config.toml" <<'EOF'
# This sentinel config must remain byte-for-byte unchanged.
[output]
mode = "type"
file_mode = "overwrite"
EOF
config_hash_before=$(sha256sum "$test_home/.config/voxtype/config.toml" | cut -d' ' -f1)

cat > "$test_bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
case ${1:-} in
  binds) printf '[]\n' ;;
  reload|configerrors) ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$test_bin/hyprctl"

cat > "$test_bin/voxtype" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
root=${VOICE_NOTES_TEST_ROOT:?}
state="$root/runtime/voxtype/state"
case ${1:-} in
  status)
    value=idle
    [[ -f $state ]] && IFS= read -r value < "$state"
    printf '{"class":"%s","alt":"%s"}\n' "$value" "$value"
    ;;
  record)
    case ${2:-} in
      start)
        capture=""
        printf '%s\n' "$*" >> "$root/voxtype-calls"
        for argument in "${@:3}"; do
          case $argument in --file=*) capture=${argument#--file=} ;; esac
        done
        [[ -n $capture ]] || exit 2
        printf '%s\n' "$capture" > "$root/current-capture"
        printf 'recording\n' > "$state"
        ;;
      stop)
        printf '%s\n' "$*" >> "$root/voxtype-calls"
        capture=$(<"$root/current-capture")
        if [[ ${VOICE_NOTES_FAKE_RESULT:-success} == stopped ]]; then
          printf 'stopped\n' > "$state"
        else
          printf 'transcribing\n' > "$state"
          cp -- "$root/next-transcription" "$capture"
          printf 'idle\n' > "$state"
        fi
        ;;
      cancel)
        printf 'idle\n' > "$state"
        ;;
      *) exit 2 ;;
    esac
    ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$test_bin/voxtype"
printf 'idle\n' > "$test_runtime/voxtype/state"

run_notes() {
  HOME="$test_home" XDG_STATE_HOME="$test_state" XDG_RUNTIME_DIR="$test_runtime" \
    VOICE_NOTES_TEST_ROOT="$test_root" VOICE_NOTES_FINALIZE_ATTEMPTS=20 \
    VOICE_NOTES_FINALIZE_INTERVAL=0.05 PATH="$test_bin:$PATH" \
    "$notes_binary" "$@"
}

wait_for_processing() {
  local expected=$1 value attempt
  for attempt in $(seq 1 80); do
    value=$(jq -r .processing < <(run_notes state 5))
    [[ $value == "$expected" ]] && return 0
    sleep 0.05
  done
  printf 'timed out waiting for processing=%s\n' "$expected" >&2
  return 1
}

run_notes init >/dev/null
run_notes target "$test_home/notes/inbox.md" >/dev/null
run_notes template '- [ ] {text}' >/dev/null
run_notes binding 'ctrl + f10' >/dev/null

doctor=$(run_notes doctor)
[[ $(jq -r .ready <<< "$doctor") == true ]]
[[ $(jq -r '.checks[] | select(.id == "transcription") | .ok' <<< "$doctor") == true ]]
[[ $(jq -r .assurance <<< "$doctor") == 'Voice Notes does not modify Voxtype configuration.' ]]

printf 'existing note' > "$test_home/notes/inbox.md"
printf 'first line\nsecond line\n' > "$test_root/next-transcription"
run_notes record start
capture=$(<"$test_root/current-capture")
[[ $capture == "$test_state/voice-notes/captures/"capture.*.txt ]]
! grep -Fq -- "--file=$test_home/notes/inbox.md" "$test_root/voxtype-calls"
! grep -Fq -- '--profile' "$test_root/voxtype-calls"
run_notes record stop
wait_for_processing false

cat > "$test_root/expected" <<'EOF'
existing note
- [ ] first line
- [ ] second line
EOF
cmp -s "$test_root/expected" "$test_home/notes/inbox.md"
[[ ! -e $capture ]]

printf 'third line\n' > "$test_root/next-transcription"
run_notes record start
run_notes record stop
wait_for_processing false
printf '%s\n' '- [ ] third line' >> "$test_root/expected"
cmp -s "$test_root/expected" "$test_home/notes/inbox.md"

config_hash_after=$(sha256sum "$test_home/.config/voxtype/config.toml" | cut -d' ' -f1)
[[ $config_hash_after == "$config_hash_before" ]]
[[ -z $(jq -r .pipelineError < <(run_notes state 5)) ]]
[[ $(jq -r '.recent[-1]' < <(run_notes state 5)) == '- [ ] third line' ]]

# Timestamp tokens use the recording-start epoch and custom GNU date formats.
run_notes template '[{date}] {text} @{datetime} / {datetime:%H%M}' >/dev/null
printf 'timestamped note\n' > "$test_root/next-transcription"
run_notes record start
timestamp_capture=$(<"$test_root/current-capture")
printf '946684800\n' > "$timestamp_capture.epoch"
run_notes record stop
wait_for_processing false
timestamp_line="[$(date --date='@946684800' '+%Y-%m-%d')] timestamped note @$(date --date='@946684800' '+%Y-%m-%d %H:%M') / $(date --date='@946684800' '+%H%M')"
printf '%s\n' "$timestamp_line" >> "$test_root/expected"
cmp -s "$test_root/expected" "$test_home/notes/inbox.md"

# An unsafe timestamp format is omitted without losing the dictated text.
run_notes template '[{datetime:%n}]{text}' >/dev/null
printf 'safe fallback\n' > "$test_root/next-transcription"
run_notes record start
run_notes record stop
wait_for_processing false
printf '%s\n' '[]safe fallback' >> "$test_root/expected"
cmp -s "$test_root/expected" "$test_home/notes/inbox.md"

# Structurally malformed templates are rejected before recording starts.
if run_notes template '{date:%Y {text}' >/dev/null 2>&1; then
  printf 'expected malformed timestamp token to fail\n' >&2
  exit 1
fi

printf 'will not be delivered\n' > "$test_root/next-transcription"
run_notes record start
failed_capture=$(<"$test_root/current-capture")
VOICE_NOTES_FAKE_RESULT=stopped run_notes record stop
wait_for_processing false
[[ -e $failed_capture ]]
pipeline_error=$(jq -r .pipelineError < <(run_notes state 5))
[[ $pipeline_error == *'Capture retained at '* ]]
cmp -s "$test_root/expected" "$test_home/notes/inbox.md"

doctor=$(run_notes doctor)
[[ $(jq -r .ready <<< "$doctor") == false ]]
[[ $(jq -r '.checks[] | select(.id == "transcription") | .ok' <<< "$doctor") == false ]]
[[ $(sha256sum "$test_home/.config/voxtype/config.toml" | cut -d' ' -f1) == "$config_hash_before" ]]

printf 'Voice Notes pipeline tests passed\n'

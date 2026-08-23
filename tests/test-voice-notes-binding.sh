#!/usr/bin/env bash
set -euo pipefail

# Verify managed Hyprland binding installation, overrides, and removal.

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_home="$test_root/home"
test_bin="$test_root/bin"
mkdir -p "$test_home/.config/hypr" "$test_bin"

cat > "$test_home/.config/hypr/bindings.lua" <<'EOF'
o.bind("SUPER + X", "Example", "example")
-- Hold Shift+F9 to dictate a formatted note into the active voice-notes target.
o.bind("SHIFT + F9", "Start voice-note dictation (push-to-talk)", "voice-notes record start")
o.bind("SHIFT + F9", "Stop voice-note dictation (push-to-talk)", "voice-notes record stop", { release = true })
EOF

cat > "$test_bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
case ${1:-} in
  binds)
    case ${VOICE_NOTES_TEST_CONFLICT:-none} in
      alt-f8)
        printf '[{"key":"F8","modmask":8,"description":"Existing action"}]\n'
        ;;
      default-f9)
        printf '[{"key":"F9","modmask":1,"description":"Existing Shift F9 action"}]\n'
        ;;
      all-f9)
        printf '[{"key":"F9","modmask":1,"description":"Existing Shift action"},{"key":"F9","modmask":4,"description":"Existing Ctrl action"},{"key":"F9","modmask":8,"description":"Existing Alt action"},{"key":"F9","modmask":64,"description":"Existing Super action"}]\n'
        ;;
      other-voice-note)
        printf '[{"key":"F7","modmask":4,"description":"Another voice-note tool"}]\n'
        ;;
      unavailable) exit 1 ;;
      *) printf '[]\n' ;;
    esac
    ;;
  reload|configerrors) ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$test_bin/hyprctl"

run_notes() {
  HOME="$test_home" XDG_STATE_HOME="$test_root/state" \
    PATH="$test_bin:$PATH" "$repo_dir/bin/voice-notes" "$@"
}

run_notes init >/dev/null
[[ $(run_notes template) == '- [ ] {text}' ]]
run_notes binding --install
grep -Fq 'pcall(require, "hypr.voice-notes-bindings")' "$test_home/.config/hypr/bindings.lua"
! grep -Fq 'voice-notes record start' "$test_home/.config/hypr/bindings.lua"
[[ -z $(run_notes binding) ]]
! grep -Fq 'voice-notes record start' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'hl.unbind' "$test_home/.config/hypr/voice-notes-bindings.lua"
grep -Fq 'hl.define_submap("voice-notes-shortcut-capture"' "$test_home/.config/hypr/voice-notes-bindings.lua"
grep -Fq 'non_consuming = true' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'voice-notes-cancel-window' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'voice_notes_cancel_window' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'voice-notes record cancel' "$test_home/.config/hypr/voice-notes-bindings.lua"
luac -p "$test_home/.config/hypr/voice-notes-bindings.lua"

run_notes binding 'control+f10' >/dev/null
[[ $(run_notes binding) == 'CTRL + F10' ]]
grep -Fq 'o.bind("CTRL + F10"' "$test_home/.config/hypr/voice-notes-bindings.lua"
grep -Fq "$repo_dir/bin/voice-notes record start" "$test_home/.config/hypr/voice-notes-bindings.lua"
grep -Fq "$repo_dir/bin/voice-notes record stop" "$test_home/.config/hypr/voice-notes-bindings.lua"
[[ $(jq -r .bindingOverride < <(run_notes state)) == false ]]

conflict_output="$test_root/conflict-output"
if VOICE_NOTES_TEST_CONFLICT=alt-f8 run_notes binding 'alt + f8' >"$conflict_output" 2>&1; then
  printf 'expected binding collision to fail\n' >&2
  exit 1
fi
grep -Fq 'Existing action' "$conflict_output"
[[ $(run_notes binding) == 'CTRL + F10' ]]

# Explicit confirmation creates a reversible override in the managed file.
VOICE_NOTES_TEST_CONFLICT=alt-f8 run_notes binding --override 'alt + f8' >/dev/null
[[ $(run_notes binding) == 'ALT + F8' ]]
[[ $(jq -r .bindingOverride < <(run_notes state)) == true ]]
grep -Fq 'hl.unbind("ALT + F8")' "$test_home/.config/hypr/voice-notes-bindings.lua"
unbind_line=$(grep -nF 'hl.unbind("ALT + F8")' "$test_home/.config/hypr/voice-notes-bindings.lua" | cut -d: -f1)
bind_line=$(grep -nF 'o.bind("ALT + F8"' "$test_home/.config/hypr/voice-notes-bindings.lua" | head -1 | cut -d: -f1)
((unbind_line < bind_line))

# A later free choice regenerates the file and removes the old unbind.
run_notes binding 'ctrl + f10' >/dev/null
[[ $(jq -r .bindingOverride < <(run_notes state)) == false ]]
! grep -Fq 'hl.unbind' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'ALT + F8' "$test_home/.config/hypr/voice-notes-bindings.lua"

# Clearing also regenerates the file, restoring any previously overridden key.
VOICE_NOTES_TEST_CONFLICT=alt-f8 run_notes binding --override 'alt + f8' >/dev/null
run_notes binding --clear >/dev/null
[[ -z $(run_notes binding) ]]
[[ $(jq -r .bindingOverride < <(run_notes state)) == false ]]
! grep -Fq 'hl.unbind' "$test_home/.config/hypr/voice-notes-bindings.lua"
run_notes binding 'ctrl + f10' >/dev/null

# A similarly named third-party binding is not mistaken for Voice Notes' own.
if VOICE_NOTES_TEST_CONFLICT=other-voice-note run_notes binding 'ctrl + f7' >/dev/null 2>&1; then
  printf 'expected other voice-note binding collision to fail\n' >&2
  exit 1
fi
[[ $(run_notes binding) == 'CTRL + F10' ]]

# Failure to inspect live bindings fails closed and preserves the previous state.
if VOICE_NOTES_TEST_CONFLICT=unavailable run_notes binding 'ctrl + f11' >/dev/null 2>&1; then
  printf 'expected unavailable collision inspection to fail\n' >&2
  exit 1
fi
[[ $(run_notes binding) == 'CTRL + F10' ]]

# A fresh install remains unbound without needing to inspect other bindings.
rm -f "$test_root/state/voice-notes/binding" "$test_root/state/voice-notes/binding-override"
VOICE_NOTES_TEST_CONFLICT=unavailable run_notes binding --install >/dev/null
[[ -z $(run_notes binding) ]]
[[ $(jq -r .bindingOverride < <(run_notes state)) == false ]]
! grep -Fq 'voice-notes record start' "$test_home/.config/hypr/voice-notes-bindings.lua"
! grep -Fq 'hl.unbind' "$test_home/.config/hypr/voice-notes-bindings.lua"

# Removing the integration deletes only Voice Notes-owned configuration and
# preserves user bindings and saved note state.
run_notes binding 'ctrl + f10' >/dev/null
printf '%s\n' 'o.bind("SUPER + Y", "Later user binding", "later")' \
  >> "$test_home/.config/hypr/bindings.lua"
run_notes binding --remove-integration >/dev/null
[[ ! -e $test_home/.config/hypr/voice-notes-bindings.lua ]]
! grep -Fq 'hypr.voice-notes-bindings' "$test_home/.config/hypr/bindings.lua"
grep -Fq 'o.bind("SUPER + X", "Example", "example")' "$test_home/.config/hypr/bindings.lua"
grep -Fq 'o.bind("SUPER + Y", "Later user binding", "later")' "$test_home/.config/hypr/bindings.lua"
[[ -z $(run_notes binding) ]]
[[ $(run_notes target) == "$test_home/notes/inbox.md" ]]

# The cleanup is idempotent, but refuses to remove an unrecognized file.
run_notes binding --remove-integration >/dev/null
printf '%s\n' '-- user-owned replacement' > "$test_home/.config/hypr/voice-notes-bindings.lua"
if run_notes binding --remove-integration >/dev/null 2>&1; then
  printf 'expected unrecognized binding file removal to fail\n' >&2
  exit 1
fi
grep -Fq -- '-- user-owned replacement' "$test_home/.config/hypr/voice-notes-bindings.lua"

printf 'Voice Notes binding tests passed\n'

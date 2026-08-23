#!/usr/bin/env bash
set -euo pipefail

# Verify Neovim reconciliation against an isolated temporary target.

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT

test_lua="$test_root/test.lua"
test_file="$test_root/inbox.md"
cat > "$test_lua" <<'EOF'
local path = vim.env.LIVE_EDIT_TEST_FILE
local plugin = vim.env.LIVE_EDIT_TEST_PLUGIN

local function write_disk(text)
  local fd = assert(vim.uv.fs_open(path, "w", 420))
  assert(vim.uv.fs_write(fd, text, 0))
  assert(vim.uv.fs_close(fd))
end

local warnings = {}
vim.notify = function(message, level)
  if level == vim.log.levels.WARN and tostring(message):find("live-edit:", 1, true) then
    table.insert(warnings, tostring(message))
  end
end

local function check(condition, message)
  if condition then return true end
  vim.api.nvim_err_writeln(message)
  vim.cmd("cquit 1")
  return false
end

pcall(vim.uv.fs_unlink, path)
vim.cmd("edit " .. vim.fn.fnameescape(path))
dofile(plugin)
vim.api.nvim_exec_autocmds("VimEnter", {})

vim.defer_fn(function()
  write_disk("created externally\n")
end, 200)

vim.defer_fn(function()
  if not check(vim.api.nvim_buf_get_lines(0, 0, -1, false)[1] == "created externally",
      "new external file was not loaded") then return end
  if not check(not vim.bo.modified, "new external file left the buffer modified") then return end
  if not check(#warnings == 0, "new external file emitted a warning") then return end
  write_disk("replacement\n")
end, 1300)

vim.defer_fn(function()
  if not check(vim.api.nvim_buf_get_lines(0, 0, -1, false)[1] == "replacement",
      "clean non-append rewrite was not loaded") then return end
  if not check(not vim.bo.modified, "clean rewrite left the buffer modified") then return end
  if not check(#warnings == 0, "clean rewrite emitted a warning") then return end
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "local unsaved edit" })
  write_disk("external replacement\n")
end, 2500)

vim.defer_fn(function()
  if not check(vim.api.nvim_buf_get_lines(0, 0, -1, false)[1] == "local unsaved edit",
      "external rewrite replaced unsaved edits") then return end
  if not check(#warnings == 1,
      "deferred rewrite should warn once, got " .. #warnings) then return end
  if not check(warnings[1]:find("while unsaved edits exist", 1, true),
      "unexpected deferred warning") then return end
  vim.cmd("qa!")
end, 4700)
EOF

LIVE_EDIT_TEST_PLUGIN="$repo_dir/share/live-edit/plugin/live-edit.lua" \
  LIVE_EDIT_TEST_FILE="$test_file" \
  NVIM_LOG_FILE="$test_root/nvim.log" \
    nvim --headless -u NONE -n -c "luafile $test_lua"

printf 'live-edit tests passed\n'

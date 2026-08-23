-- Add append-aware synchronization to a normal Neovim session.
-- Neovim's own configuration remains in control of layout and presentation.

if vim._live_edit_timer then
  vim._live_edit_timer:stop()
  if not vim._live_edit_timer:is_closing() then
    vim._live_edit_timer:close()
  end
  vim._live_edit_timer = nil
end

local group = vim.api.nvim_create_augroup("LiveEdit", { clear = true })
local disk_snapshots = {}
local deferred_disk = {}
local tracked_buffers = {}

local function read_disk(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" then
    return nil
  end

  local fd = vim.uv.fs_open(path, "r", 438)
  if not fd then
    return nil
  end

  local stat = vim.uv.fs_fstat(fd)
  local data = stat and vim.uv.fs_read(fd, stat.size, 0) or nil
  vim.uv.fs_close(fd)
  return data
end

local function remember_disk(buf)
  local data = read_disk(buf)
  if data ~= nil then
    disk_snapshots[buf] = data
    deferred_disk[buf] = nil
  end
end

local function attach(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  if vim.api.nvim_buf_get_name(buf) == "" then
    return
  end

  tracked_buffers[buf] = true
  vim.bo[buf].autoread = false
  remember_disk(buf)
end

local function appended_lines(suffix)
  if suffix:sub(-1) == "\n" then
    suffix = suffix:sub(1, -2)
  end
  if suffix == "" then
    return {}
  end
  return vim.split(suffix, "\n", { plain = true })
end

local function reload_clean_buffer(buf, win)
  local old_line_count = vim.api.nvim_buf_line_count(buf)
  local cursor = vim.api.nvim_win_get_cursor(win)
  local was_following = cursor[1] >= old_line_count
  vim.api.nvim_buf_call(buf, function()
    vim.cmd("silent edit!")
  end)
  remember_disk(buf)

  local new_line_count = vim.api.nvim_buf_line_count(buf)
  local row = was_following and new_line_count or math.min(cursor[1], new_line_count)
  local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  pcall(vim.api.nvim_win_set_cursor, win, { row, math.min(cursor[2], #line) })
end

local function sync_current_buffer()
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()

  if not tracked_buffers[buf] or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if vim.bo[buf].buftype ~= "" or vim.api.nvim_get_mode().mode ~= "n" then
    return
  end

  local disk = read_disk(buf)
  local previous_disk = disk_snapshots[buf]
  if disk == nil then
    return
  end
  if previous_disk == nil then
    if not vim.bo[buf].modified then
      reload_clean_buffer(buf, win)
    elseif deferred_disk[buf] ~= disk then
      deferred_disk[buf] = disk
      vim.notify("live-edit: external file creation deferred while unsaved edits exist", vim.log.levels.WARN)
    end
    return
  end
  if disk == previous_disk then
    deferred_disk[buf] = nil
    return
  end

  local is_append = disk:sub(1, #previous_disk) == previous_disk
    and (#previous_disk == 0 or previous_disk:sub(-1) == "\n")
  if not is_append then
    if not vim.bo[buf].modified then
      reload_clean_buffer(buf, win)
    elseif deferred_disk[buf] ~= disk then
      deferred_disk[buf] = disk
      vim.notify("live-edit: external non-append change deferred while unsaved edits exist", vim.log.levels.WARN)
    end
    return
  end

  deferred_disk[buf] = nil

  local was_modified = vim.bo[buf].modified
  local old_line_count = vim.api.nvim_buf_line_count(buf)
  local cursor = vim.api.nvim_win_get_cursor(win)
  local was_following = cursor[1] >= old_line_count
  local lines = appended_lines(disk:sub(#previous_disk + 1))

  if #lines > 0 then
    local is_empty_buffer = old_line_count == 1
      and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
      and not was_modified
    if is_empty_buffer then
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    else
      vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)
    end
  end

  vim.bo[buf].endofline = disk:sub(-1) == "\n"

  local wrote, write_error = pcall(function()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent write!")
    end)
  end)
  if not wrote then
    vim.notify("live-edit: could not save merged note: " .. write_error, vim.log.levels.ERROR)
    return
  end
  remember_disk(buf)

  if was_following and not was_modified and #lines > 0 then
    vim.schedule(function()
      local target_win = vim.fn.bufwinid(buf)
      if target_win ~= -1 then
        local new_line_count = vim.api.nvim_buf_line_count(buf)
        pcall(vim.api.nvim_win_set_cursor, target_win, { new_line_count, 0 })
      end
    end)
  end
end

vim.api.nvim_create_autocmd("VimEnter", {
  group = group,
  callback = function()
    vim.schedule(function()
      attach(vim.api.nvim_get_current_buf())
    end)
  end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
  group = group,
  callback = function(args)
    if next(tracked_buffers) == nil then
      attach(args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd("BufWritePost", {
  group = group,
  callback = function(args)
    if tracked_buffers[args.buf] then
      remember_disk(args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
  group = group,
  callback = function(args)
    tracked_buffers[args.buf] = nil
    disk_snapshots[args.buf] = nil
    deferred_disk[args.buf] = nil
  end,
})

vim.api.nvim_create_autocmd("FileChangedShell", {
  group = group,
  callback = function(args)
    if tracked_buffers[args.buf] then
      vim.v.fcs_choice = ""
    else
      vim.v.fcs_choice = "ask"
    end
  end,
})

vim.api.nvim_create_autocmd("ModeChanged", {
  group = group,
  callback = function()
    if vim.api.nvim_get_mode().mode == "n" then
      vim.schedule(sync_current_buffer)
    end
  end,
})

local timer = vim.uv.new_timer()
vim._live_edit_timer = timer
timer:start(750, 750, vim.schedule_wrap(sync_current_buffer))

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    if timer then
      timer:stop()
      if not timer:is_closing() then
        timer:close()
      end
      if vim._live_edit_timer == timer then
        vim._live_edit_timer = nil
      end
    end
  end,
})

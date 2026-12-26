local api = vim.api
local autocmd = api.nvim_create_autocmd
local sensitive = require("sensitive")
local focused_win = api.nvim_get_current_win()
local foreground = api.nvim_get_current_buf()
local saved_clipboard
local switching = false

-- nvim_win_set_buf on another split emits BufEnter without moving focus.
local function is_focused_window()
  return api.nvim_get_current_win() == focused_win
end

local function set_clipboard(private)
  if private then
    saved_clipboard = saved_clipboard or vim.o.clipboard
    vim.o.clipboard = ""
  elseif saved_clipboard and not switching then
    vim.o.clipboard = saved_clipboard
    saved_clipboard = nil
  end
end

local function protect_file(buf)
  local private = sensitive.refresh(buf)
  -- :checktime and background renames can temporarily make another buffer current.
  if buf == foreground or (switching and private and buf == api.nvim_get_current_buf()) then
    set_clipboard(private)
  end
end

-- A temporary window switch can return silently. Even a scheduled callback
-- may run mid-command. Only resume sharing once the user has control again.
local function confirm_focus()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if switching or win ~= focused_win or buf ~= foreground then
    switching = false
    focused_win, foreground = win, buf
    set_clipboard(sensitive.matches(api.nvim_buf_get_name(buf)))
  end
end

autocmd("SafeState", { callback = confirm_focus })
-- Typeahead can arrive before SafeState. Ignore :normal from plugins and read hooks.
vim.on_key(function(_, typed)
  if typed ~= "" then
    confirm_focus()
  end
end, api.nvim_create_namespace("SensitiveClipboard"))

-- Command-line buffers already exist at startup. BufReadPre alone is too late for swap.
for _, buf in ipairs(api.nvim_list_bufs()) do
  protect_file(buf)
end

-- :bdelete resets local options *after* BufDelete. Re-arm an unlisted buffer
-- on entering its replacement, or on the next tick if it was already hidden.
-- Unlike :edit, bufload() can reuse it without emitting BufAdd.
local deleted = {}
local function protect_unlisted()
  for buf in pairs(deleted) do
    deleted[buf] = nil
    if api.nvim_buf_is_valid(buf) and not vim.bo[buf].buflisted and not api.nvim_buf_is_loaded(buf) then
      sensitive.refresh(buf)
    end
  end
end

autocmd("BufDelete", {
  callback = function(event)
    if sensitive.matches(api.nvim_buf_get_name(event.buf)) then
      deleted[event.buf] = true
      vim.schedule(protect_unlisted)
    end
  end,
})

-- BufNew covers naming an unnamed buffer. BufAdd also covers reopening after :bdelete.
autocmd({ "BufNew", "BufAdd", "BufReadPre", "BufNewFile", "BufFilePost", "BufEnter", "WinEnter" }, {
  callback = function(event)
    if event.event == "WinEnter" then
      switching = true
      focused_win = api.nvim_get_current_win()
      foreground = event.buf
    elseif event.event == "BufEnter" then
      protect_unlisted()
      if is_focused_window() then
        foreground = event.buf
      end
    end
    protect_file(event.buf)
  end,
})

-- 'backupskip' matches the written path, not the target of a symlink.
autocmd({ "BufWritePre", "FileWritePre", "FileAppendPre" }, {
  callback = function(event)
    if sensitive.is_alias(event.match) then
      local glob = vim.fn.escape(event.match, [[\,*?[]{}~]])
      local before = vim.o.backupskip
      vim.opt.backupskip:append(glob)
      if vim.o.backupskip ~= before then
        -- Also clean up after a failed write, when BufWritePost won't fire.
        vim.schedule(function()
          vim.opt.backupskip:remove(glob)
        end)
      end
    end
  end,
})

-- Don't continue comments on new lines.
autocmd("BufEnter", {
  command = "setlocal fo-=c fo-=r fo-=o",
})

-- Restore cursor location when file is opened
autocmd("BufReadPost", {
  command = [[silent! normal! g`"zv]],
})

return { is_focused_window = is_focused_window }

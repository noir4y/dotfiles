-- Neovim 0.12 needs a window-local working directory for each netrw listing.
local api = vim.api
local state = require("privacy-state")

local new_split
local function enter_directory(event, keep_cwd)
  local win = api.nvim_get_current_win()
  if event.event == "DirChanged" then
    if not vim.v.event.changed_window then
      vim.w.temporary_cwd = nil
      vim.w.pending_lcd = nil
    end
    return
  elseif event.event == "WinLeave" then
    new_split = nil
  elseif event.event == "WinNew" then
    new_split = win
    local tab, nr = unpack(vim.fn.win_id2tabwin(state.focused_win))
    if nr > 0 and vim.fn.haslocaldir(nr, tab) == 1 and vim.fn.haslocaldir() == 0 then
      -- Otherwise win_execute() restores the foreground window's local cwd as the global cwd.
      vim.cmd("noautocmd lcd .")
      vim.w.temporary_cwd = true
    end
  elseif event.event == "WinEnter" and new_split ~= win and vim.w.temporary_cwd then
    vim.w.temporary_cwd = nil
    vim.cmd.cd({
      args = { vim.fn.getcwd(-1, -1) },
      magic = { file = false, bar = false },
      mods = { noautocmd = true },
    })
  end

  local path = api.nvim_buf_get_name(event.buf)
  local buf = vim.bo[event.buf]
  if buf.buftype ~= "" or vim.fn.isdirectory(path) == 0 then
    if event.event == "BufEnter" then
      new_split = nil
    end
    vim.w.directory_buf = nil
    return
  end
  if event.event == "WinNew" or event.event == "WinLeave" then
    vim.w.directory_buf = event.buf
    return
  end
  if new_split == win and event.event == "BufEnter" then
    new_split = nil
    vim.w.pending_lcd = true
    -- win_execute() can restore the original window without another WinEnter.
    vim.schedule(function()
      if win == api.nvim_get_current_win() and event.buf == api.nvim_get_current_buf() then
        local pending = vim.w.pending_lcd
        vim.w.pending_lcd = nil
        enter_directory(event, not pending)
      end
    end)
    return
  end
  if #api.nvim_list_wins() > 1 and win ~= state.focused_win then
    return
  end

  local rendered = buf.filetype == "netrw" and api.nvim_buf_line_count(event.buf) > 1
  if vim.w.directory_buf == event.buf and (event.event == "WinEnter" or rendered) then
    return
  end
  if not keep_cwd then
    vim.cmd.lcd({ args = { path }, magic = { file = false, bar = false } })
  end
  vim.w.directory_buf = event.buf
  if not rendered then
    vim.cmd("packadd! netrw")
    buf.modifiable = true
    vim.fn["netrw#LocalBrowseCheck"](path)
  end
end

return function(event)
  vim.g.netrw_dirhistmax = 0
  -- The narrow listing tries to unmap missing buffer-local w and b (E31).
  vim.g.netrw_liststyle = 2
  api.nvim_create_autocmd({ "BufEnter", "WinNew", "WinEnter", "WinLeave", "DirChanged" }, {
    group = api.nvim_create_augroup("DotfilesDirectory", { clear = true }),
    nested = true,
    callback = enter_directory,
  })
  local first = api.nvim_get_current_win()
  enter_directory(event)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    if win ~= first and vim.fn.isdirectory(api.nvim_buf_get_name(buf)) == 1 then
      api.nvim_set_current_win(win)
    end
  end
  if api.nvim_get_current_win() ~= first then
    api.nvim_set_current_win(first)
  end
end

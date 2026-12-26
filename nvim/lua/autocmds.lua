local autocmd = vim.api.nvim_create_autocmd
local sensitive = require("sensitive")
local saved_clipboard

local function protect_file(buf, focused)
  local private = sensitive.matches(vim.api.nvim_buf_get_name(buf))
  -- :saveas and :file keep the original undo history, including deleted lines.
  if private or vim.b[buf].sensitive_history then
    vim.b[buf].sensitive_history = true
    vim.bo[buf].swapfile, vim.bo[buf].undofile = false, false
    -- A previously ordinary buffer may already have a Copilot client.
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, name = "copilot" })) do
      vim.lsp.buf_detach_client(buf, client.id)
    end
  end

  -- :checktime temporarily makes a background buffer current during BufReadPre.
  if focused and buf == vim.api.nvim_get_current_buf() then
    if private then
      saved_clipboard = saved_clipboard or vim.o.clipboard
      vim.o.clipboard = ""
    elseif saved_clipboard then
      vim.o.clipboard = saved_clipboard
      saved_clipboard = nil
    end
  end
end

-- Command-line buffers already exist at startup. BufReadPre alone is too late for swap.
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
  protect_file(buf, true)
end

autocmd({ "BufNew", "BufReadPre", "BufNewFile", "BufFilePost", "BufEnter" }, {
  callback = function(event)
    protect_file(event.buf, event.event == "BufEnter" or event.event == "BufFilePost")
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

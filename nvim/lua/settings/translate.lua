local sensitive = require('sensitive')

require('comment-translate').setup({
  target_language = 'ja',
  translate_service = 'google', -- 'google' or 'llm'
  hover = {
    enabled = false,
    auto = false,
  },
  immersive = {
    enabled = false,
  },
  cache = {
    enabled = true,
    max_entries = 1000,
  },
  max_length = 5000,
  targets = {
    comment = true,
    string = true,
  },
  -- llm = {
  --   provider = 'ollama', -- 'openai' | 'anthropic' | 'gemini' | 'ollama'
  --   api_key = nil,
  --   model = 'translategemma:4b',
  --   timeout = 20,
  -- },
  keymaps = {
    hover = false,
    hover_manual = false,
    replace = false,
    toggle = false, -- The immersive toggle enables automatic translation across buffers.
  },
})

-- Manual popups need dismissal even when the plugin's automatic hover is off.
-- Inspect the cursor only while a result is visible.
local hover = require('comment-translate.ui').hover
local is_focused_window = require('autocmds').is_focused_window
vim.api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'BufEnter', 'WinEnter' }, {
  group = vim.api.nvim_create_augroup('ManualTranslation', { clear = true }),
  callback = function(event)
    local win = vim.api.nvim_get_current_win()
    if event.event == 'BufEnter' and not is_focused_window() then
      return
    end
    local popup = hover.winid()
    if popup and (win == popup or hover.is_hover_buffer(event.buf)) then
      return
    end
    hover.cancel_pending()
    local moved = event.event == 'CursorMoved' or event.event == 'CursorMovedI'
    if not popup then
      return
    end
    if not moved or not require('comment-translate.parser').get_text_at_cursor() then
      hover.close()
    end
  end,
})

local function manual(mode, key, action)
  vim.keymap.set(mode, key, function()
    if sensitive.matches(vim.api.nvim_buf_get_name(0)) then
      vim.notify('Translation disabled for sensitive files', vim.log.levels.WARN)
      return ''
    end
    return '<Plug>(comment-translate-' .. action .. ')'
  end, { expr = true, desc = 'Comment Translate: ' .. action })
end

manual('n', '<leader>th', 'hover')
manual('n', '<leader>tc', 'hover-manual')
manual('x', '<leader>tr', 'replace')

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

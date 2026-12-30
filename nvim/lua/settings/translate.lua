local sensitive = require('sensitive')

local options = {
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
    hover = '<leader>th',
    hover_manual = '<leader>tc',
    replace = '<leader>tr',
    toggle = false,
  },
}

local api = vim.api
local commands = require('comment-translate.commands')
local hover = require('comment-translate.ui').hover
local parser = require('comment-translate.parser')
local group = api.nvim_create_augroup('ManualTranslation', { clear = true })
local source

local function cancel()
  source = nil
  hover.cancel_pending()
end

local function dismiss()
  cancel()
  hover.close()
end

api.nvim_create_autocmd('WinClosed', {
  group = group,
  callback = function(event)
    -- The plugin clears its window ID before closing a popup to replace it.
    if tonumber(event.match) == hover.winid() then
      cancel()
    end
  end,
})

local function refresh_popup()
  local popup = hover.winid()
  if not source.is_current() then
    if not popup or parser.get_text_at_cursor() ~= source.text then
      dismiss()
      return
    end
    source.finish = nil
    hover.cancel_pending()
  end
  if not popup then
    return
  end
  local buf = api.nvim_win_get_buf(popup)
  if vim.bo[buf].modified then
    return
  end
  local config = api.nvim_win_get_config(popup)
  local width = vim.b[buf].manual_translation_width
  if not width then
    width = 0
    for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
      width = math.max(width, vim.fn.strdisplaywidth(line) + 2)
    end
    vim.b[buf].manual_translation_width = width
  end
  width = math.min(width, math.floor(vim.o.columns * 0.8))
  local height = math.min(api.nvim_buf_line_count(buf), math.floor(vim.o.lines * 0.6))
  local opts = vim.lsp.util.make_floating_popup_options(width, height, {
    border = config.border,
    offset_x = 2,
    zindex = config.zindex,
  })
  opts.height = math.max(1, opts.height)
  api.nvim_win_set_config(popup, opts)
end

api.nvim_create_autocmd({ 'WinScrolled', 'VimResized' }, {
  group = group,
  callback = function(event)
    if not source or not hover.winid() then
      return
    end
    local win = source.win
    local key = tostring(win)
    if (event.event == 'VimResized' or event.match == key or vim.v.event[key]) and api.nvim_win_is_valid(win) then
      api.nvim_win_call(win, refresh_popup)
    end
  end,
})

-- A temporary WinEnter can return silently, even after scheduled work runs.
local function confirm_focus()
  if not source then
    return
  end
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if win == source.win and buf == source.buf then
    local finish = source.finish
    if finish then
      source.finish = nil
      finish()
    end
  elseif win ~= hover.winid() and not hover.is_hover_buffer(buf) then
    dismiss()
  end
end

local function request_hover()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if win == hover.winid() then
    return commands.hover_translate()
  end
  local is_current = hover.begin_manual_request()
  local text = parser.get_text_at_cursor()
  if require('comment-translate.config').translation_error() or not is_current() then
    return
  end
  if not text then
    dismiss()
    vim.notify('No comment or string found', vim.log.levels.INFO)
    return
  end
  if source and (win ~= source.win or buf ~= source.buf or text ~= source.text) then
    hover.close()
    if not is_current() then
      return
    end
  end
  local request = { win = win, buf = buf, text = text, is_current = is_current }
  source = request
  local previous = hover.winid()
  require('comment-translate.translate').translate(text, nil, nil, function(result)
    if source ~= request then
      return
    end
    local function finish()
      if not is_current() or (previous and hover.winid() ~= previous) then
        return
      end
      if result then
        hover.show(result, { source_text = text })
      else
        vim.notify('Translation failed', vim.log.levels.ERROR)
      end
    end
    if api.nvim_get_current_win() == win then
      finish()
    else
      request.finish = finish
    end
  end)
end

api.nvim_create_autocmd({ 'BufReadPost', 'BufNewFile' }, {
  group = group,
  callback = function(event)
    if source and event.buf == source.buf then
      dismiss()
    end
  end,
})
api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'BufEnter' }, {
  group = group,
  callback = function(event)
    if not source or api.nvim_get_current_win() ~= source.win then
      return
    end
    if event.buf ~= source.buf then
      dismiss()
    elseif event.event ~= 'BufEnter' then
      refresh_popup()
    end
  end,
})
api.nvim_create_autocmd({ 'SafeState', 'TermEnter' }, { group = group, callback = confirm_focus })
vim.on_key(function(_, typed)
  if typed ~= '' then
    confirm_focus()
  end
end, api.nvim_create_namespace('ManualTranslation'))

local function is_sensitive(buf)
  return sensitive.matches(api.nvim_buf_get_name(buf or 0))
end

parser.unfiltered_get_all_comments = parser.unfiltered_get_all_comments or parser.get_all_comments
function parser.get_all_comments(buf)
  if is_sensitive(buf) then
    return {}
  end
  return parser.unfiltered_get_all_comments(buf)
end

-- Renaming a buffer leaves changedtick intact, even if the original name returns.
local replacement_versions = setmetatable({}, { __mode = 'v' })
api.nvim_create_autocmd({ 'BufNew', 'BufFilePost' }, {
  group = group,
  callback = function(event)
    replacement_versions[event.buf] = nil
    if is_sensitive(event.buf) and commands.is_immersive_enabled(event.buf) then
      commands.update_immersive(event.buf)
    end
  end,
})

local function replace_selection()
  local buf = api.nvim_get_current_buf()
  local name = api.nvim_buf_get_name(buf)
  local version = replacement_versions[buf] or {}
  replacement_versions[buf] = version

  -- The new name is visible before BufFilePost runs for the source buffer.
  local function same_source()
    return replacement_versions[buf] == version
      and api.nvim_buf_is_valid(buf)
      and api.nvim_buf_get_name(buf) == name
  end

  local provider = require('comment-translate.translate')
  local translate = provider.translate
  provider.translate = function(text, target, from, callback, ...)
    -- Selection capture can trigger other translations through ModeChanged or vim.on_key.
    if debug.getinfo(2, 'f').func ~= commands.replace_selection then
      return translate(text, target, from, callback, ...)
    end
    provider.translate = translate
    if api.nvim_get_current_buf() ~= buf or not same_source() then
      return
    end
    translate(text, target, from, function(result)
      if same_source() then
        callback(result)
      end
    end, ...)
  end
  local ok, err = pcall(commands.replace_selection)
  provider.translate = translate
  assert(ok, err)
end

local function guarded(action)
  return function()
    if is_sensitive(0) then
      vim.notify('Translation disabled for sensitive files', vim.log.levels.WARN)
      return
    end
    action()
  end
end

local function setup()
  require('comment-translate').setup(options)
  dismiss()
  -- The plugin's deferred reposition closes the popup if the original column changed.
  api.nvim_clear_autocmds({ group = 'CommentTranslateHover', event = 'WinScrolled' })

  local translate = guarded(request_hover)
  api.nvim_create_user_command('CommentTranslateHover', translate, { desc = 'Translate comment/string at cursor' })
  for _, action in ipairs({ 'hover', 'hover-manual' }) do
    vim.keymap.set('n', '<Plug>(comment-translate-' .. action .. ')', translate, {
      silent = true,
      desc = 'Comment Translate: ' .. action,
    })
  end

  local replace = guarded(replace_selection)
  api.nvim_create_user_command('CommentTranslateReplace', replace, {
    range = true,
    desc = 'Replace selected text with translation',
  })
  vim.keymap.set('x', '<Plug>(comment-translate-replace)', replace, {
    silent = true,
    desc = 'Comment Translate: Replace selection',
  })
end

setup()
api.nvim_create_user_command('CommentTranslateSetup', setup, { desc = 'Reapply translation settings' })
vim.keymap.set('n', '<leader>tt', guarded(commands.toggle_immersive), { desc = 'Comment Translate: toggle' })

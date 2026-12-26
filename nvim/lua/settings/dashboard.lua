local api = vim.api
local config_dir = vim.fn.resolve(vim.fn.stdpath('config'))
local logo = vim.fs.joinpath(vim.fs.dirname(config_dir), 'logo.txt')
local header = vim.fn.filereadable(logo) == 1 and vim.fn.readfile(logo) or {}
local first_line = vim.fn.match(header, [[\S]])

-- Hyper redraws the header on resize. Animate over it once per dashboard,
-- then let the centered header remain after the terminal exits.
local function animate_logo()
  if vim.bo.filetype ~= 'dashboard' or vim.b.dashboard_logo_started then
    return
  end
  vim.b.dashboard_logo_started = true

  local width = vim.fn.max(vim.tbl_map(api.nvim_strwidth, header))
  local col = math.floor((api.nvim_win_get_width(0) - width) / 2)
  local row = vim.fn.nextnonblank(1) - vim.fn.line('w0') - first_line
  if col < 0 or row < 0 or row + #header > api.nvim_win_get_height(0) then
    return
  end

  local preview = api.nvim_create_buf(false, true)
  vim.bo[preview].bufhidden = 'wipe'
  vim.bo[preview].filetype = 'dashboardpreview'
  api.nvim_open_win(preview, false, {
    relative = 'win',
    row = row,
    col = col,
    width = width,
    height = #header,
    focusable = false,
    style = 'minimal',
    noautocmd = true,
  })

  local function stop()
    if api.nvim_buf_is_valid(preview) then
      api.nvim_buf_delete(preview, { force = true })
    end
  end

  api.nvim_create_autocmd({ 'BufWinLeave', 'VimResized', 'WinResized' }, {
    buffer = api.nvim_get_current_buf(),
    callback = stop,
    once = true,
  })
  local job = api.nvim_buf_call(preview, function()
    return vim.fn.jobstart({
      'tte',
      '--input-file',
      logo,
      'beams',
      '--beam-row-symbols',
      '☆',
      '･',
      '･',
      '--beam-column-symbols',
      '☆',
      '･',
      '･',
    }, { term = true, on_exit = vim.schedule_wrap(stop) })
  end)
  if job <= 0 then
    stop()
  end
end

if first_line >= 0 and vim.fn.executable('tte') == 1 then
  api.nvim_create_autocmd('User', {
    group = api.nvim_create_augroup('DashboardLogo', { clear = true }),
    pattern = 'DashboardLoaded',
    callback = animate_logo,
  })
end

local dashboard = require('dashboard')
dashboard.setup({
  theme = 'hyper',
  config = {
    disable_move = true,
    week_header = {
      enable = false,
    },
    header = header,
    footer = {},
    shortcut = {},
    project = {
      action = function(path)
        local ok, fzf_lua = pcall(require, 'fzf-lua')
        if ok then
          fzf_lua.files({ cwd = path })
          return
        end

        local escaped = vim.fn.fnameescape(path)
        if vim.fn.exists(':Telescope') == 2 then
          vim.cmd('Telescope find_files cwd=' .. escaped)
          return
        end

        vim.cmd('edit ' .. escaped)
      end,
    },
    mru = {
      cwd_only = true,
    },
  },
  hide = {
    statusline = true,
    tabline = true,
    winbar = true,
  },
})

-- dashboard-nvim otherwise reuses an empty file buffer and changes its filetype.
api.nvim_create_user_command('Dashboard', function()
  if api.nvim_buf_get_name(0) ~= '' and api.nvim_buf_line_count(0) == 1 and api.nvim_get_current_line() == '' then
    vim.cmd.enew()
  end
  dashboard:instance()
end, {})

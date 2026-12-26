-- Called from smoke.lua after the translation plugin has loaded.
local api = vim.api
local provider = require("comment-translate.translate")
local parser = require("comment-translate.parser")
local get_text = parser.get_text_at_cursor
local hover = require("comment-translate.ui").hover
local original = provider.translate
local requests = {}

local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), "xt", false)
end

local function request(key)
  local before = #requests
  keys(key)
  assert(#requests == before + 1, key .. " should request one translation")
  return requests[#requests]
end

local function show(key)
  request(key)("translated comment")
  local win = assert(hover.winid(), key .. " did not show a popup")
  assert(api.nvim_win_get_config(win).relative ~= "")
  assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, 1, false)[1] == "translated comment")
  return win
end

local function check_idle()
  local before = #requests
  local config = require("comment-translate.config").config
  local parsed = false
  parser.get_text_at_cursor = function(...)
    parsed = true
    return get_text(...)
  end
  vim.cmd("doautocmd CursorMoved")
  vim.cmd("doautocmd CursorMovedI")
  vim.cmd("doautocmd CursorHold")
  vim.cmd("doautocmd CursorHoldI")
  vim.wait(config.hover.delay + 100)
  parser.get_text_at_cursor = get_text
  assert(not parsed, "Movement parsed a buffer without a popup")
  assert(#requests == before, "Idle event requested translation")
  assert(not config.hover.auto and not config.immersive.enabled, "Automatic translation enabled")
end

local function run()
  local previous = api.nvim_get_current_buf()
  local dir = vim.fn.tempname()
  assert(vim.fn.mkdir(dir, "p") == 1)
  local source = vim.fs.joinpath(dir, "translate.sh")
  local private = vim.fs.joinpath(dir, ".env.translate")
  local lines = { "# sample comment", "echo example" }
  vim.fn.writefile(lines, source)
  vim.fn.writefile(lines, private)

  local background = api.nvim_get_current_win()
  vim.cmd.split(source)
  api.nvim_win_set_cursor(0, { 1, 5 })
  check_idle()
  local other = vim.fn.bufadd(vim.fs.joinpath(dir, "background.txt"))
  vim.cmd.CommentTranslateHover()
  api.nvim_win_set_buf(background, other)
  assert(requests[#requests])("command result")
  assert(hover.winid(), "A background split canceled the direct hover command")
  api.nvim_win_set_buf(background, previous)
  assert(hover.winid(), "A background split closed the command popup")
  hover.close()
  local first = show("<Space>th")
  api.nvim_win_set_buf(background, other)
  assert(api.nvim_win_is_valid(first), "An unrelated split dismissed the translation")
  local reply = request("<Space>tc")
  api.nvim_win_set_buf(background, previous)
  reply("new result")
  assert(hover.winid() and not api.nvim_win_is_valid(first), "A background change canceled a pending request")
  first = hover.winid()
  keys("l")
  vim.cmd("doautocmd CursorMoved")
  assert(api.nvim_win_is_valid(first), "Moving within the comment dismissed its translation")
  local late = request("<Space>tc")
  keys("j")
  vim.cmd("doautocmd CursorMoved")
  assert(
    vim.wait(1000, function()
      return not api.nvim_win_is_valid(first)
    end),
    "Translation remained open over code"
  )
  keys("k")
  vim.cmd("doautocmd CursorMoved")
  late("obsolete translation")
  assert(not hover.winid(), "A late reply resurrected a dismissed popup after returning to the comment")
  local second = show("<Space>tc")
  local pending = request("<Space>th")
  vim.cmd.edit(private)
  assert(not api.nvim_win_is_valid(second), "Translation followed the user into another buffer")
  pending("obsolete translation")
  assert(not hover.winid(), "Late reply opened a popup in another buffer")

  api.nvim_win_set_cursor(0, { 1, 5 })
  local before = #requests
  keys("<Space>th")
  keys("<Space>tc")
  keys("viw<Space>tr<Esc>")
  assert(#requests == before, "Sensitive shortcuts requested translation")
  vim.cmd.CommentTranslateHoverToggle()
  check_idle()

  vim.cmd.edit(source)
  api.nvim_win_set_cursor(0, { 1, 5 })
  request("viw<Space>tr")("translated")
  assert(api.nvim_get_current_line() == "# translated comment")
  vim.cmd("silent undo")
  vim.cmd.close()
  assert(api.nvim_get_current_buf() == previous)
end

provider.translate = function(_, _, _, callback)
  table.insert(requests, callback)
end
local ok, err = xpcall(run, debug.traceback)
provider.translate = original
parser.get_text_at_cursor = get_text
assert(ok, err)

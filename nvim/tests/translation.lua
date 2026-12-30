-- Called from smoke.lua after the translation plugin has loaded.
local api = vim.api
local provider = require("comment-translate.translate")
local parser = require("comment-translate.parser")
local get_text = parser.get_text_at_cursor
local hover = require("comment-translate.ui").hover
local original = provider.translate
local requests = {}
local last_text

local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), "xt", false)
end

local function request(key)
  local before = #requests
  keys(key)
  assert(#requests == before + 1, key .. " should request one translation")
  return requests[#requests]
end

local function expect_popup(text, label)
  local win = assert(hover.winid(), label .. " did not show a popup")
  assert(api.nvim_win_get_config(win).relative ~= "")
  assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, 1, false)[1] == text, label .. " showed a stale result")
  return win
end

local function show(key)
  request(key)("translated comment")
  return expect_popup("translated comment", key)
end

local function settle_scroll(win)
  api.nvim_exec_autocmds("WinScrolled", { pattern = tostring(win) })
  local settled = false
  vim.schedule(function()
    settled = true
  end)
  assert(vim.wait(1000, function()
    return settled
  end))
end

local function check_visit(label, open, close)
  local source = api.nvim_get_current_win()
  local function visit(popup)
    local count = vim.fn.winnr("$")
    open()
    assert(api.nvim_get_current_win() == source, label .. " took focus")
    settle_scroll(source)
    vim.cmd("doautocmd SafeState")
    assert(hover.winid() == popup, label .. " dismissed the translation")
    assert(vim.fn.winnr("$") > count, label .. " did not open a window")
  end

  local first = show("<Space>th")
  api.nvim_exec_autocmds("WinScrolled", { pattern = tostring(source) })
  local reply = request("l<Space>tc")
  vim.cmd("doautocmd CursorMoved")
  visit(first)
  vim.cmd("doautocmd CursorMoved")
  reply("new result")
  expect_popup("new result", label)
  hover.close()
  close()
  keys("h")

  local before = #requests
  vim.cmd.CommentTranslateHover()
  local pending = assert(requests[before + 1])
  visit()
  pending("command result")
  expect_popup("command result", label)
  hover.close()
  close()
end

local function check_window_switches(background)
  check_visit("Background split", function()
    vim.fn.win_execute(background, "split other.txt | call wait(20, {-> 0})")
  end, function()
    api.nvim_win_close(vim.fn.bufwinid("other.txt"), false)
  end)
  local tree = require("nvim-tree.api").tree
  check_visit("Unfocused tree", function()
    tree.toggle({ focus = false })
    assert(tree.is_visible())
    local directory = vim.uv.fs_realpath(vim.fn.expand("%:p:h"))
    assert(tree.get_nodes().absolute_path == directory, "Reopened tree lost the source directory")
  end, tree.close)
  local function toggle_dap()
    keys("<F9>")
  end
  check_visit("F9", toggle_dap, toggle_dap)

  local source = api.nvim_get_current_win()
  for _, confirm in ipairs({ "idle", "input" }) do
    local popup = show("<Space>th")
    local late = request("<Space>tc")
    api.nvim_set_current_win(background)
    if confirm == "idle" then
      vim.cmd("doautocmd SafeState")
      api.nvim_set_current_win(source)
    else
      keys("<C-w>p")
    end
    assert(api.nvim_get_current_win() == source)
    assert(not api.nvim_win_is_valid(popup), "Translation followed a window switch on " .. confirm)
    late("obsolete translation")
    assert(not hover.winid(), "A window switch revived a stale reply on " .. confirm)
  end

  local first = show("<Space>th")
  local before = #requests
  vim.cmd("split | CommentTranslateHover")
  assert(api.nvim_get_current_win() ~= source)
  assert(not api.nvim_win_is_valid(first), "A new request inherited the previous window's popup")
  vim.cmd("doautocmd CursorMoved")
  assert(requests[before + 1])("other window")
  expect_popup("other window", "Immediate request in another split")
  hover.close()
  vim.cmd.close()

  show("<Space>th")
  vim.cmd.new()
  api.nvim_open_term(0, {})
  vim.cmd("doautocmd TermEnter")
  assert(not hover.winid(), "Translation followed the user into a terminal")
  vim.cmd("close!")
end

local function check_pending_reply(background)
  local popup = show("<Space>th")
  local pending = request("<Space>tc")
  api.nvim_set_current_win(popup)
  vim.cmd("doautocmd SafeState")
  keys("<C-w>c")
  vim.cmd("doautocmd SafeState")
  assert(not api.nvim_win_is_valid(popup))
  pending("obsolete translation")
  assert(not hover.winid(), "A late reply reopened an explicitly closed popup")

  popup = show("<Space>th")
  pending = request("<Space>tc")
  api.nvim_set_current_win(popup)
  pending("deferred translation")
  hover.close()
  vim.cmd("doautocmd SafeState")
  assert(not hover.winid(), "A deferred reply reopened a popup closed by the plugin")

  local source = api.nvim_get_current_win()
  for _, leave in ipairs({ false, true }) do
    show("<Space>th")
    keys("2j")
    vim.cmd("doautocmd CursorMoved")
    local reply = request("<Space>tc")
    local delivered
    vim.schedule(function()
      delivered = api.nvim_get_current_win()
      reply("another comment")
    end)
    vim.fn.win_execute(background, "vsplit other.txt | call wait(40, {-> 0})")
    assert(delivered == vim.fn.bufwinid("other.txt"), "Reply missed the background command")
    assert(api.nvim_get_current_win() == source and not hover.winid(), "Displayed a reply for the wrong comment")
    if leave then
      api.nvim_set_current_win(background)
      vim.cmd("doautocmd SafeState")
      api.nvim_set_current_win(source)
    end
    vim.cmd("doautocmd SafeState")
    if leave then
      assert(not hover.winid(), "Leaving the source revived a deferred reply")
    else
      expect_popup("another comment", "Reply received in a background window")
      hover.close()
    end
    api.nvim_win_close(delivered, false)
    api.nvim_win_set_cursor(source, { 1, 5 })
  end
end

local function check_reloads(dir)
  vim.cmd.split(vim.fs.joinpath(dir, "new.sh"))
  api.nvim_set_current_line("# unsaved comment")
  api.nvim_win_set_cursor(0, { 1, 0 })
  show("<Space>th")
  vim.cmd("edit!")
  assert(api.nvim_get_current_line() == "" and not hover.winid(), "Discarding a new file left its translation open")
  vim.cmd.close()

  api.nvim_buf_set_lines(0, 1, 2, false, { "# unsaved comment" })
  api.nvim_win_set_cursor(0, { 2, 5 })
  show("<Space>th")
  vim.cmd("edit!")
  assert(not hover.winid(), "Reloading the source left a discarded comment's translation open")

  api.nvim_win_set_cursor(0, { 1, 5 })
  show("<Space>th")
  package.loaded["settings.translate"] = nil
  require("settings.translate")
  keys("j")
  vim.cmd("doautocmd CursorMoved")
  assert(not hover.winid(), "Reloading translation settings left an orphaned popup")
  api.nvim_win_set_cursor(0, { 1, 5 })
end

local function check_scroll()
  local win = api.nvim_get_current_win()
  local height = api.nvim_win_get_height(win)
  local padding = vim.fn["repeat"]({ "echo example" }, height)
  api.nvim_buf_set_lines(0, 0, 0, false, padding)
  api.nvim_buf_set_lines(0, -1, -1, false, padding)
  api.nvim_win_set_cursor(win, { height + 1, 5 })
  keys("zz")
  vim.cmd("redraw!")
  local popup = show("<Space>th")
  api.nvim_exec_autocmds("WinScrolled", { pattern = tostring(win) })
  keys("l")
  vim.cmd("doautocmd CursorMoved")
  keys("zb")
  vim.cmd("redraw!")
  settle_scroll(win)
  vim.cmd("redraw!")
  assert(hover.winid() == popup, "Scrolling and moving within a comment closed the popup")
  local top = api.nvim_win_get_position(popup)[1] + 1
  local bottom = top + api.nvim_win_get_height(popup) + 1
  local cursor = vim.fn.screenpos(win, height + 1, 7).row
  assert(cursor > 0 and (cursor < top or cursor > bottom), "The translation covers the cursor")
  hover.close()
  api.nvim_win_set_cursor(win, { 1, 5 })
  vim.cmd("edit!")
end

local function check_width()
  local original_columns = vim.o.columns
  vim.o.columns = 80
  vim.cmd.vsplit()
  api.nvim_win_set_width(0, 32)
  vim.wo.winfixwidth = true
  request("<Space>th")("short\n" .. string.rep("訳", 60))
  local popup = assert(hover.winid())
  assert(api.nvim_win_get_width(popup) == 64)
  vim.o.columns = 180
  assert(api.nvim_win_get_width(0) == 32)
  assert(api.nvim_win_get_width(popup) == 122, "Widening the editor did not reveal the whole translation")
  vim.o.columns = 70
  assert(api.nvim_win_get_width(popup) == 56, "Shrinking the editor left the translation too wide")
  hover.close()
  vim.cmd.close()
  vim.o.columns = original_columns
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

local replace_command = ":<C-U>CommentTranslateReplace<CR>"

local function check_replacement()
  vim.cmd.new()
  local lines = { "alpha", "bravo", "charlie" }
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  keys("ggV<Esc>")
  local before = #requests
  local ok, err = pcall(vim.cmd, "2,2CommentTranslateReplace")
  assert(#requests == before, "Line range requested a translation")
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), lines), "Line range changed the buffer")
  assert(not ok and err:find("E481:"), "Expected E481 for a line range")

  for _, action in ipairs({ "<Space>tr", replace_command }) do
    local function replace(selection, text, result, expected)
      api.nvim_buf_set_lines(0, 0, -1, false, { "a猫b", "c犬d" })
      local key = "gg0" .. selection .. action
      request(key)(result)
      assert(last_text == text, key .. " sent the wrong selection")
      assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), expected), key .. " replaced the wrong text")
    end
    replace("lv", "猫", "cat", { "acatb", "c犬d" })
    replace("Vj", "a猫b\nc犬d", "cat\ndog", { "cat", "dog" })
    replace("l<C-V>j", "猫\n犬", "cat\ndog", { "acatb", "cdogd" })
  end
  vim.cmd("bwipeout!")
end

local function check_manual(source, private)
  check_replacement()
  vim.cmd.edit(source)
  api.nvim_win_set_cursor(0, { 1, 5 })
  for _, key in ipairs({ "<Space>th", "<Space>tc", "<Cmd>CommentTranslateHover<CR>" }) do
    show(key)
    assert(last_text == "sample comment", key .. " sent the wrong comment")
    hover.close()
  end
  for _, key in ipairs({ "viw<Space>tr", "viw" .. replace_command }) do
    request(key)("translated")
    assert(last_text == "sample", key .. " sent the wrong selection")
    assert(api.nvim_get_current_line() == "# translated comment")
    vim.cmd("silent undo")
  end

  for _, key in ipairs({ "viw<Space>tr", "viw:<C-U>CommentTranslateReplace<CR>" }) do
    local before = #requests
    local late = request(key)
    assert(last_text == "sample", key .. " sent the wrong selection")
    local during = request(key)
    local delivered
    api.nvim_create_autocmd("BufNew", {
      once = true,
      callback = function()
        delivered = true
        during("stale")
      end,
    })
    vim.cmd.file(private .. ".pending")
    assert(delivered, "Reply missed the rename")
    assert(api.nvim_get_current_line() == "# sample comment", key .. " applied a reply during rename")
    late("stale")
    assert(api.nvim_get_current_line() == "# sample comment", key .. " edited a protected file")
    vim.cmd.file(source)

    late = request(key)
    vim.cmd.file(private .. ".pending")
    vim.cmd.file(source)
    late("stale")
    assert(api.nvim_get_current_line() == "# sample comment", key .. " revived a stale reply")

    local fresh = request(key)
    local other = api.nvim_create_buf(false, true)
    api.nvim_buf_set_name(other, private .. ".other")
    fresh("translated")
    assert(#requests == before + 4, key .. " sent extra requests on rename")
    assert(api.nvim_get_current_line() == "# translated comment", key .. " canceled a valid replacement")
    api.nvim_buf_delete(other, {})
    vim.cmd("silent undo")
  end

  vim.cmd.edit(private)
  api.nvim_win_set_cursor(0, { 1, 5 })
  local before = #requests
  for _, key in ipairs({
    "<Space>th",
    "<Space>tc",
    "viw<Space>tr<Esc>",
    "<Cmd>CommentTranslateHover<CR>",
    "viw" .. replace_command,
  }) do
    keys(key)
    assert(#requests == before, key .. " requested translation in a protected file")
    assert(api.nvim_get_current_line() == "# private comment", key .. " changed protected text")
  end
end

local function check_immersive(source, private)
  for _, toggle in ipairs({ "<Space>tt", "<Cmd>CommentTranslateToggle<CR>" }) do
    local before = #requests
    vim.cmd.edit(source)
    assert(#requests == before, "Protected shortcut enabled translation globally")
    request(toggle)
    local active = #requests
    vim.cmd.edit(private)
    assert(#requests == active, toggle .. " translated a protected buffer on entry")
    api.nvim_set_current_line("# changed private comment")
    vim.cmd("silent write")
    assert(#requests == active, toggle .. " translated a protected buffer on save")
    vim.cmd.CommentTranslateUpdate()
    assert(#requests == active, "Explicit update translated a protected buffer")
    vim.cmd.CommentTranslateToggle()
  end

  vim.cmd.edit(source)
  local reply = request("<Space>tt")
  local before = #requests
  vim.cmd.file(private .. ".renamed")
  reply("first comment")
  assert(#requests == before, "Translation continued after a protected rename")
  vim.cmd.CommentTranslateToggle()

  vim.cmd.enew()
  vim.bo.filetype = "sh"
  api.nvim_buf_set_lines(0, 0, -1, false, vim.fn.readfile(source))
  reply = request("<Space>tt")
  before = #requests
  local delivered
  api.nvim_create_autocmd("BufWritePre", {
    once = true,
    callback = function()
      delivered = true
      reply("first comment")
    end,
  })
  vim.cmd.write(private .. ".new")
  assert(delivered, "Reply missed the first write")
  assert(#requests == before, "Translation continued during a protected first write")
  vim.cmd.CommentTranslateToggle()
end

local function run()
  local previous = api.nvim_get_current_buf()
  local dir = vim.fn.tempname()
  assert(vim.fn.mkdir(dir, "p") == 1)
  local source = vim.fs.joinpath(dir, "translate.sh")
  local private = vim.fs.joinpath(dir, ".env.translate")
  local lines = { "# sample comment", "echo example", "# another comment" }
  vim.fn.writefile(lines, source)
  vim.fn.writefile({ "# private comment" }, private)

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
  check_window_switches(background)
  check_pending_reply(background)
  check_reloads(dir)
  check_scroll()
  check_width()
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
  show("<Space>th")
  local count = #requests
  keys("j<Space>tc")
  vim.cmd("doautocmd CursorMoved")
  assert(#requests == count and not hover.winid(), "A request on code kept the previous comment's translation")
  keys("k")
  local second = show("<Space>tc")
  local pending = request("<Space>th")
  vim.cmd.edit(private)
  assert(not api.nvim_win_is_valid(second), "Translation followed the user into another buffer")
  pending("obsolete translation")
  assert(not hover.winid(), "Late reply opened a popup in another buffer")

  local start = #requests
  vim.cmd.CommentTranslateToggle()
  assert(#requests == start, "Command translated a protected buffer on activation")
  vim.cmd.edit(source)
  assert(#requests == start + 1, "Command did not enable translation for ordinary files")
  vim.cmd.edit(private)
  assert(#requests == start + 1, "Command translated a protected buffer on return")
  vim.cmd.CommentTranslateToggle()

  check_manual(source, private)
  vim.cmd.CommentTranslateSetup()
  check_idle()
  check_manual(source, private)
  local before = #requests
  keys("<Space>tt")
  assert(#requests == before, "Sensitive toggle requested translation")
  vim.cmd.CommentTranslateHoverToggle()
  check_idle()

  check_immersive(source, private)
  vim.cmd.close()
  assert(api.nvim_get_current_buf() == previous)
end

provider.translate = function(text, _, _, callback)
  last_text = text
  table.insert(requests, callback)
end
local ok, err = xpcall(run, debug.traceback)
provider.translate = original
parser.get_text_at_cursor = get_text
assert(ok, err)

-- Run at startup in a dedicated process. This test edits only temporary files.
local api = vim.api
local tests = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
assert(
  vim.v.vim_did_enter == 0 and vim.fn.argc() == 0 and #api.nvim_list_uis() == 0,
  "Run with nvim --headless -i NONE -c 'luafile tests/smoke.lua'"
)

local registry = require("mason-registry")
registry.get_installed_package_names = function()
  return { "eslint-lsp", "stylua" }
end
registry.get_all_package_specs = function()
  return {
    { name = "eslint-lsp", neovim = { lspconfig = "eslint" } },
    { name = "stylua", neovim = { lspconfig = "stylua" } },
  }
end

local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), "xt", false)
end

local function expect_notification(pattern, action, ...)
  local notify, received = vim.notify, false
  vim.notify = function(message, ...)
    if type(message) == "string" and message:find(pattern, 1, true) then
      received = true
    else
      notify(message, ...)
    end
  end
  local ok, err = pcall(action, ...)
  vim.notify = notify
  assert(ok, err)
  assert(received, "Missing notification: " .. pattern)
end

local function format(provider, pending)
  -- none-ls can emit LspRequest completion before it delivers the edits.
  local client = assert(vim.lsp.get_clients({ bufnr = 0, name = provider or "null-ls" })[1])
  local request, replied = client.request, false
  function client:request(method, params, handler, buf)
    if method ~= "textDocument/formatting" then
      return request(self, method, params, handler, buf)
    end
    return request(self, method, params, function(...)
      handler(...)
      replied = true
    end, buf)
  end
  keys("<A-f>")
  client.request = request
  if pending then
    assert(not replied, "Alt-f blocked until the response")
    pending()
  end
  assert(
    vim.wait(8000, function()
      return replied
    end),
    "Missing formatting response from " .. client.name
  )
end

local function check_format(provider, expected)
  local requests = {}
  local id = api.nvim_create_autocmd("LspRequest", {
    callback = function(event)
      local request = event.data.request
      if request.type == "pending" and request.method == "textDocument/formatting" then
        table.insert(requests, vim.lsp.get_client_by_id(event.data.client_id).name)
      end
    end,
  })
  format(provider)
  api.nvim_del_autocmd(id)
  assert(vim.deep_equal(requests, { provider }), "Expected only " .. provider .. ", got " .. vim.inspect(requests))
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), expected), "Unexpected edits from " .. provider)
end

local function check_snapshot()
  local source, params = api.nvim_get_current_buf(), { textDocument = {} }
  local deprecate, deprecated = vim.deprecate, false
  vim.deprecate = function(name, ...)
    deprecated = deprecated or name == "vim.uri_from_bufnr"
    return deprecate(name, ...)
  end
  local copy = require("settings.null-ls").snapshot(source, params)
  vim.deprecate = deprecate
  local to_buf = vim.uri and vim.uri.to_buf or vim.uri_to_bufnr
  assert(copy ~= source and to_buf(params.textDocument.uri) == copy, "Expected the URI to resolve to the snapshot")
  assert(params.bufnr == source, "Expected project tools to use the source buffer")
  api.nvim_buf_delete(copy, { force = true })
  assert(not deprecated, "Alt-f snapshot used deprecated vim.uri_from_bufnr")
end

local function check_language(file, source, server, expected)
  vim.fn.writefile(source, file)
  vim.cmd.edit(file)
  assert(vim.treesitter.highlighter.active[api.nvim_get_current_buf()], file .. " has no highlighter")
  assert(vim.bo.indentexpr:find("nvim%-treesitter"), file .. " has no Tree-sitter indentation")
  assert(
    vim.wait(10000, function()
      return #vim.lsp.get_clients({ bufnr = 0, name = server, method = "textDocument/hover" }) > 0
        and #vim.lsp.get_clients({ bufnr = 0, name = "null-ls", method = "textDocument/formatting" }) > 0
    end),
    "Missing LSP or formatter for " .. file
  )
  assert(#vim.lsp.get_clients({ bufnr = 0 }) == 2, "Expected only " .. server .. " and null-ls for " .. file)
  assert(vim.bo.omnifunc ~= "lsp#complete" and vim.bo.omnifunc ~= "")
  assert(vim.fn.maparg("gh", "n") ~= "")
  check_format("null-ls", expected)
end

local function check_gitsigns()
  local dir = vim.fn.tempname()
  assert(vim.fn.mkdir(dir) == 1)
  local function git(...)
    local result = vim.system({ "git", ... }, { cwd = dir }):wait()
    assert(result.code == 0, result.stderr)
    return result.stdout
  end
  local path = dir .. "/hunks.txt"
  local lines = vim.fn.range(1, 20)
  vim.fn.writefile(lines, path)
  git("init", "-q")
  git("add", "hunks.txt")
  git("-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-qm", "base")
  lines[3], lines[12] = "first", "second"
  table.remove(lines, 18)
  vim.fn.writefile(lines, path)
  vim.cmd.edit(path)

  local function changes(count)
    assert(vim.wait(3000, function()
      local status = vim.b.gitsigns_status_dict
      return status and status.changed == count and status.removed == 1
    end), "Expected " .. count .. " unstaged changes and one deletion")
  end
  changes(2)
  local left = api.nvim_get_current_win()
  vim.cmd("rightbelow vsplit")
  local right = api.nvim_get_current_win()
  for _, key in ipairs({ "r", "R" }) do
    api.nvim_set_current_win(right)
    keys("3G<Space>h" .. key .. "<Esc>")
    assert(api.nvim_get_current_win() == left, "Space h followed by " .. key .. " must move left")
    assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), vim.fn.readfile(path)), "Unexpected Git reset")
  end
  api.nvim_win_close(right, false)

  assert(vim.fn.maparg("<Space>Hs", "n", false, true).buffer == 1)
  for _, order in ipairs({
    { first = "3G", last = "12G", keep = "first", undo = "second" },
    { first = "12G", last = "3G", keep = "second", undo = "first" },
  }) do
    keys(order.first .. "<Space>Hs")
    changes(1)
    keys(order.last .. "<Space>Hs")
    changes(0)
    keys(order.first .. "<Space>Hu")
    changes(1)
    local index = git("show", ":hunks.txt")
    assert(index:find(order.keep) and not index:find(order.undo), "Undo must follow staging history")
    keys("<Space>Hs")
    changes(2)
    assert(git("diff", "--cached") == "", "Staging a staged hunk should unstage it")
  end

  local function deleted(count)
    assert(vim.wait(3000, function()
      vim.cmd.redraw()
      return #api.nvim_buf_get_extmarks(0, -1, 0, -1, { type = "virt_lines" }) == count
    end), "Expected " .. count .. " inline deletions")
  end
  keys("<Space>td")
  deleted(3)
  keys("5G")
  api.nvim_exec_autocmds("CursorMoved", {})
  deleted(3)
  keys("<Space>td")
  deleted(0)
  keys("<Space>td")
  deleted(3)
  vim.cmd.enew()
  vim.cmd.edit(path)
  deleted(0)
end

local function check_completion()
  vim.cmd.enew()
  keys("iapplefruit")
  local cmp = require("cmp")

  local function complete(words, input, expected, prefix)
    local ready, closed, mode
    local previews = {}
    local sequence = table.concat(input)
    vim.keymap.set("i", "<Plug>(WaitForCompletion)", function()
      ready = vim.wait(2000, cmp.visible)
        and #cmp.get_entries() == #vim.split(words, " ")
        and not cmp.get_selected_entry()
    end, { buffer = true })
    local id = api.nvim_create_autocmd("SafeState", {
      buffer = 0,
      callback = vim.schedule_wrap(function()
        local next_key = input[#previews + 2]
        if next_key then
          table.insert(previews, api.nvim_get_current_line())
          api.nvim_feedkeys(vim.keycode(next_key), "t", false)
        else
          closed = not cmp.visible()
          mode = api.nvim_get_mode().mode
          local finish = vim.endswith(sequence, "<CR>") and "x<Esc>" or "<Esc>"
          api.nvim_feedkeys(vim.keycode(finish), "t", false)
        end
      end),
    })
    api.nvim_buf_set_lines(0, 0, -1, false, { words, prefix or "  ap" })
    local confirmed = false
    local unsubscribe = cmp.event:on("confirm_done", function()
      confirmed = true
    end)
    api.nvim_feedkeys(vim.keycode("GA<C-a><Plug>(WaitForCompletion)" .. input[1]), "xt!", false)
    api.nvim_del_autocmd(id)
    unsubscribe()
    assert(ready, "Expected unselected completions for " .. words)
    assert(closed, sequence .. " left the completion menu open")
    assert(mode == "i", sequence .. " left Insert mode")
    assert(confirmed == (sequence:find("<C-y>", 1, true) ~= nil), "Unexpected confirmation state after " .. sequence)
    local actual = api.nvim_buf_get_lines(0, 0, -1, false)
    assert(vim.deep_equal(actual, expected), "Unexpected lines after " .. sequence .. ": " .. vim.inspect(actual))
    return previews
  end

  complete("applefruit", { "<CR>" }, { "applefruit", "  ap", "  x" })
  complete("applefruit", { "<Down>", "<C-y>" }, { "applefruit", "  applefruit" })
  for _, key in ipairs({ "<Down>", "<Tab>", "<C-n>", "<C-p>" }) do
    complete("applefruit", { key, "<CR>" }, { "applefruit", "  applefruitx" })
    complete("applefruit", { key, "<C-e>" }, { "applefruit", "  ap" })
    complete("applefruit", { key .. "<CR>" }, { "applefruit", "applefruitx" }, "ap")
    complete("applefruit", { key .. "<C-e>" }, { "applefruit", "ap" }, "ap")
  end
  for _, pair in ipairs({ { "<Down>", "<Tab>" }, { "<Up>", "<S-Tab>" } }) do
    local input = { pair[1], pair[2], "<C-e>" }
    local single = complete("applefruit", input, { "applefruit", "  ap" })
    assert(vim.deep_equal(single, { "  applefruit", "  ap" }), "Unexpected wraparound: " .. vim.inspect(single))
    local words = "applefruit apricot"
    local multiple = complete(words, input, { words, "  ap" })
    table.sort(multiple)
    assert(vim.deep_equal(multiple, { "  applefruit", "  apricot" }), "Unexpected previews: " .. vim.inspect(multiple))
    complete(words, { table.concat(input) }, { words, "  ap" })
    for _, candidates in ipairs({ "applefruit", "applefruit apply" }) do
      complete(candidates, { table.concat(input) }, { candidates, "  appl" }, "  appl")
    end
  end

  local start = { line = 0, character = 0 }
  local edit = { range = { start = start, ["end"] = start }, newText = "import " }
  local item = { label = "applefruit", additionalTextEdits = { edit } }
  local source = cmp.register_source("with_edit", {
    complete = function(_, _, callback)
      callback({ item })
    end,
  })
  cmp.setup.buffer({ sources = { { name = "with_edit" } } })
  complete("fruit", { "<Down><CR>" }, { "fruit", "  applefruitx" })
  complete("fruit", { "<Down><C-y>" }, { "import fruit", "  applefruit" })
  item.insertText = "apple  pie"
  for _, input in ipairs({ { "<Down><C-y>" }, { "<Down>", "<C-y>" } }) do
    complete("fruit", input, { "import fruit", "let user = apple  pie" }, "let user = ap")
  end
  complete("fruit", { "<Down><C-e>" }, { "fruit", "let user = ap" }, "let user = ap")
  assert(vim.bo.softtabstop == 2, "Completion changed softtabstop")
  item.insertTextFormat = vim.lsp.protocol.InsertTextFormat.Snippet
  item.insertText = "applefruit(${1:arg})$0"
  complete("fruit", { "<Down><C-y>x" }, { "import fruit", "  applefruit(x)" })
  cmp.unregister_source(source)
  vim.cmd("bwipeout!")
end

local function check_tabline()
  local original_columns = vim.o.columns
  vim.o.columns = 120
  vim.cmd.edit("src/a.txt")
  local first = api.nvim_get_current_buf()
  vim.cmd.tabedit("spec/a.txt")
  local second = api.nvim_get_current_buf()
  keys("ichanged<Esc>")
  keys("gT")
  assert(api.nvim_get_current_buf() == first)

  local function expect_label(label)
    local line
    local found = vim.wait(1500, function()
      line = api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
      return line:find(label, 1, true)
    end)
    assert(found and vim.o.showtabline == 2, "Missing " .. label .. " in tabline: " .. line)
    return line
  end

  local line = expect_label("2+")
  assert(line:match("%f[%d]" .. first .. " %S* ?s/a%.txt"), "Missing first buffer: " .. line)
  assert(line:match("%f[%d]" .. second .. " %S* ?s/a%.txt ●"), "Missing modified buffer: " .. line)
  keys("<C-n>")
  assert(api.nvim_get_current_buf() == second)
  keys("<C-p>")
  assert(api.nvim_get_current_buf() == first)
  keys("gt")
  assert(vim.fn.tabpagenr() == 2 and api.nvim_get_current_buf() == second)
  vim.o.columns = 65
  vim.cmd("1tabnew")
  expect_label("3+")
  vim.cmd("1tabonly")
  api.nvim_buf_delete(second, { force = true })
  api.nvim_buf_delete(first, {})
  vim.o.columns = original_columns
end

local function check_display()
  local function signs()
    return api.nvim_buf_get_extmarks(0, -1, 0, -1, { type = "sign", details = true })
  end

  keys("<F5>")
  local mark = assert(signs()[1], "F5 did not place a breakpoint")[4]
  assert(vim.trim(mark.sign_text) == "⊚")
  assert(api.nvim_get_hl(0, { name = mark.sign_hl_group, link = false }).fg, "Breakpoint has no foreground color")
  keys("<F5>")
  assert(#signs() == 0, "F5 did not clear the breakpoint")

  vim.cmd.vsplit()
  local width = vim.fn.winwidth(0)
  keys("<Space>wl<CR>")
  assert(vim.fn.winwidth(0) > width, "First WinResizer invocation failed")
  keys("<Space>wh<CR>")
  assert(vim.fn.winwidth(0) == width, "Second WinResizer invocation failed")
  vim.cmd.close()
end

local function check_tree()
  local secret, cwd = api.nvim_get_current_buf(), vim.fn.getcwd()
  local directory = vim.fn.tempname()
  assert(vim.fn.mkdir(directory, "p") == 1)
  vim.fn.writefile({ "example" }, vim.fs.joinpath(directory, "unique-target.txt"))
  local builtin = vim.fn.exists("#nvim.dir#BufEnter") == 1
  if builtin then
    vim.cmd.edit(directory)
    assert(vim.bo.filetype == "directory" and vim.bo.readonly)
    api.nvim_set_current_buf(secret)
  end
  -- Exercise the actual lazy command before requiring any tree module.
  assert(not package.loaded["nvim-tree"])
  keys("<Space>n")
  local tree = require("nvim-tree.api").tree
  assert(tree.is_visible() and vim.bo.filetype == "NvimTree")
  vim.cmd.NvimTreeToggle()
  assert(not tree.is_visible() and api.nvim_get_current_buf() == secret)
  tree.toggle({ focus = false })
  assert(tree.is_visible() and api.nvim_get_current_buf() == secret and vim.o.clipboard == "")
  tree.close()
  assert(api.nvim_get_current_buf() == secret and vim.o.clipboard == "")
  assert(vim.v.errmsg == "", vim.v.errmsg)
  -- Reopening an existing directory must not let two plugins claim its buffer.
  vim.cmd.edit(directory)
  if builtin then
    assert(vim.bo.filetype == "directory" and vim.bo.readonly and not tree.is_visible())
  else
    assert(vim.bo.filetype == "NvimTree" and tree.is_visible())
    assert(tree.get_nodes().absolute_path == vim.uv.fs_realpath(directory), "Stale file tree root")
  end
  local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(listing:find("unique-target.txt", 1, true), "Opened the wrong directory")
  if not builtin then
    tree.close()
    vim.cmd.cd(cwd)
  end
  api.nvim_set_current_buf(secret)
  assert(vim.o.clipboard == "" and vim.v.errmsg == "", vim.v.errmsg)
end

local function check_dap(layout, expected)
  local dap = require("dap")
  local source, windows = api.nvim_get_current_win(), api.nvim_list_wins()
  assert(#windows == expected and not dap.session(), "Expected an idle " .. layout)
  local function expect_open(action)
    assert(vim.deep_equal(api.nvim_list_wins(), windows), action .. " changed the " .. layout)
  end

  for _, key in ipairs({ "<F1>", "<F2>", "<F3>" }) do
    keys(key)
    expect_open(key)
  end
  local select, choices, cancel = vim.ui.select
  vim.ui.select = function(items, _, callback)
    choices, cancel = items, callback
  end
  keys("<F10>")
  vim.ui.select = select
  assert(choices and #choices == 2 and choices[1].type == "php", "Missing PHP configuration picker")
  expect_open("Opening the picker")
  cancel(nil)
  local drained = false
  vim.schedule(function()
    drained = true
  end)
  assert(vim.wait(1000, function()
    return drained
  end))
  expect_open("Canceling the picker")

  local launch, id = dap.launch, 0
  dap.launch = function(_, config)
    id = id + 1
    return { id = id, config = config, on_close = {} }
  end
  dap.run(choices[1])
  local first = assert(dap.session())
  dap.run(choices[2])
  local second = assert(dap.session())
  dap.launch = launch
  assert(first ~= second)
  dap.set_session(first)
  expect_open("Switching sessions")
  local function stop(session)
    for _, callback in pairs(session.on_close) do
      callback(session)
    end
  end
  stop(first)
  assert(dap.session() == second)
  expect_open("Stopping one listener")
  stop(second)
  assert(not dap.session() and vim.deep_equal(api.nvim_list_wins(), { source }), "Last stop left the " .. layout)
end

local function run()
  assert(vim.v.errmsg == "", vim.v.errmsg)
  assert(not vim.lsp.is_enabled("eslint"), "Mason enabled ESLint")
  assert(not vim.lsp.is_enabled("stylua"), "Mason enabled StyLua as an LSP")
  local init = vim.fs.joinpath(tests, "..", "init.lua")
  assert(vim.uv.fs_realpath(vim.env.MYVIMRC or "") == vim.uv.fs_realpath(init), "Wrong init.lua for this suite")
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.cmd.cd(dir)
  check_completion()
  expect_notification("No formatter available", keys, "<A-f>")
  assert(not package.loaded["settings.null-ls"], "Formatting an empty buffer loaded none-ls")
  -- FileType can start an LSP before BufReadPre or BufNewFile loads none-ls.
  vim.cmd.enew()
  vim.cmd.setfiletype("lua")
  api.nvim_buf_set_lines(0, 0, -1, false, { "local x=1", "return x" })
  assert(
    vim.wait(10000, function()
      return #vim.lsp.get_clients({ bufnr = 0, name = "lua_ls", method = "textDocument/formatting" }) > 0
    end),
    "Missing LuaLS formatting for the unnamed buffer"
  )
  check_format("lua_ls", { "local x = 1", "return x" })
  assert(not package.loaded["null-ls"], "LSP formatting forced none-ls to load")
  vim.cmd("bwipeout!")
  vim.fn.writefile({ "root = true", "[*]", "indent_size = 4", "trim_trailing_whitespace = false" }, ".editorconfig")
  vim.fn.writefile({ "one", "two  ", "three" }, "test.md")
  vim.cmd.edit("empty.txt")
  vim.cmd.Dashboard()
  assert(vim.wait(1000, function()
    return vim.bo.filetype == "dashboard"
  end))
  vim.cmd("doautocmd VimResized")
  vim.cmd.edit("empty.txt")
  assert(vim.bo.filetype == "text")
  vim.cmd.edit("test.md")
  check_display()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    assert(vim.bo[buf].filetype ~= "dashboardpreview", "Leaked dashboard preview")
  end
  assert(vim.bo.swapfile and vim.bo.undofile and vim.o.writebackup)
  assert(vim.fn.maparg("gn", "n") == "")
  api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd("silent write")
  assert(vim.fn.readfile("test.md")[2] == "two  " and vim.fn.line(".") == 1)
  vim.fn.writefile({ "one\r", "two\r", "" }, "test.txt", "b")
  vim.cmd.edit("test.txt")
  assert(vim.bo.fileformat == "dos" and vim.bo.shiftwidth == 4)
  api.nvim_buf_set_lines(0, 1, 1, false, { "added" })
  vim.cmd("silent write")
  assert(vim.fn.readfile("test.txt", "b")[2] == "added\r")
  check_tabline()
  vim.cmd.edit(".env.test")
  assert(not vim.bo.swapfile and not vim.bo.undofile and vim.o.clipboard == "")
  local should_attach = require("lazy.core.config").plugins["copilot.lua"].opts.should_attach
  assert(not should_attach(0))
  expect_notification("Translation disabled for sensitive files", keys, "<Space>th")
  check_tree()
  vim.cmd.file("renamed.txt")
  assert(not should_attach(0), "A renamed sensitive buffer could attach to Copilot")
  vim.cmd.edit("test.html")
  keys("<Esc>")
  assert(vim.o.clipboard == "unnamedplus" and vim.bo.undofile and should_attach(0))
  assert(vim.fn.writefile({ "background" }, vim.fs.joinpath(dir, "other.txt")) == 0)
  dofile(vim.fs.joinpath(tests, "translation.lua"))
  local original = assert(vim.uv.fs_realpath(dir))
  assert(vim.uv.fs_realpath(vim.fn.getcwd(-1, -1)) == original, "Background split changed the global cwd")
  assert(vim.uv.fs_realpath(vim.fn.getcwd()) == original, "Background split changed the original window's cwd")
  vim.cmd.cd(dir)
  keys("i<div><Esc>")
  assert(api.nvim_get_current_line() == "<div></div>")
  keys("<F9>")
  assert(#api.nvim_list_wins() > 1, "F9 did not open DAP UI")
  keys("<F9>")
  assert(#api.nvim_list_wins() == 1)
  assert(vim.fn.executable(require("dap").adapters.php.command) == 1)
  local host = vim.env.NVIM_XDEBUG_HOST
  for _, config in ipairs(require("dap").configurations.php) do
    assert(config.hostname == (host and host ~= "" and host or "127.0.0.1") and config.port == 9003)
  end

  vim.cmd.cd(dir)
  for _, name in ipairs({ "package-lock.json", "package.json", "composer.json", ".luarc.json" }) do
    vim.fn.writefile({ "{}" }, name)
  end
  -- Before opt-in, neither opening TypeScript nor formatting it should use project binaries.
  vim.fn.mkdir("node_modules/.bin", "p")
  for _, bin in ipairs({ "typescript-language-server", "prettier" }) do
    local file = "node_modules/.bin/" .. bin
    vim.fn.writefile({ "#!/bin/sh", "exit 1" }, file)
    assert(vim.fn.setfperm(file, "rwx------") == 1)
  end
  check_language("test.ts", { 'const x: string="hi"' }, "ts_ls", { "const x: string = 'hi';" })
  local ts = vim.lsp.get_clients({ bufnr = 0, name = "ts_ls" })[1]
  for _, key in ipairs({ "gn", "ga", "ge" }) do
    assert(vim.fn.maparg(key, "n") == "", "ts_ls overrides built-in " .. key)
  end
  assert(vim.fn.maparg("<C-]>", "n", false, true).buffer == 1)
  vim.keymap.set("n", "<C-]>", vim.lsp.buf.definition, { buf = 0 })
  vim.cmd.luafile(vim.fs.joinpath(tests, "../lua/keymaps.lua"))
  assert(vim.fn.maparg("gh", "n") ~= "")
  vim.lsp.buf_detach_client(0, ts.id)
  assert(vim.fn.maparg("gh", "n") == "")
  assert(vim.fn.maparg("<C-]>", "n", false, true).callback == vim.lsp.buf.definition)
  check_language("test.lua", { "local x=2", "return x" }, "lua_ls", { "local x = 2", "return x" })
  check_snapshot()
  require("null-ls").disable("stylua")
  api.nvim_buf_set_lines(0, 0, 1, false, { "local x=3" })
  check_format("lua_ls", { "local x = 3", "return x" })
  require("null-ls").enable("stylua")
  -- An enabled source with a missing executable must also yield to the LSP.
  local tools = require("settings.project-tools")
  local mason = tools.mason
  tools.mason = vim.fn.tempname()
  api.nvim_buf_set_lines(0, 0, 1, false, { "local x=4" })
  check_format("lua_ls", { "local x = 4", "return x" })
  tools.mason = mason
  vim.fn.writefile({ '<ruleset name="Test"><rule ref="PSR12"/></ruleset>' }, "phpcs.xml")
  local path = vim.fs.joinpath(dir, "test.php")
  assert(not tools.find(path, "phpcs.xml"), "Project was trusted by default")
  vim.cmd("TrustProject .")
  assert(tools.find(path, "phpcs.xml"))
  -- A non-fixable long line must not discard the other PSR12 fixes.
  local long = 'echo "' .. string.rep("x", 130) .. '";'
  check_language("test.php", { "<?php", long }, "intelephense", { "<?php", "", long })
  keys("<F9>")
  check_dap("DAP UI", 7)
  require("dap").repl.open()
  check_dap("REPL", 2)
  assert(loadfile(vim.fs.joinpath(tests, "php.lua")))(format)

  -- A diagnostic on stdout must not replace the buffer, even with a zero exit status.
  vim.fn.mkdir("vendor/bin", "p")
  local bin = "vendor/bin/phpcbf"
  vim.fn.writefile({ "#!/bin/sh", "cat >/dev/null", 'echo "ERROR: failed near <?php"' }, bin)
  assert(vim.fn.setfperm(bin, "rwx------") == 1)
  api.nvim_buf_set_lines(0, 0, -1, false, { "<p><?= 1+2 ?></p>" })
  expect_notification("PHPCBF failed", format)
  assert(api.nvim_get_current_line() == "<p><?= 1+2 ?></p>")
  vim.fn.writefile({ "#!/bin/sh", "sed 's/1+2/1 + 2/'", "exit 1" }, bin)
  format()
  assert(api.nvim_get_current_line() == "<p><?= 1 + 2 ?></p>")
  assert(loadfile(vim.fs.joinpath(tests, "trust.lua")))(format)
  check_gitsigns()
  assert(vim.v.errmsg == "", vim.v.errmsg)
  print("Neovim smoke tests passed")
end

api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = vim.schedule_wrap(function()
    local ok, err = xpcall(run, debug.traceback)
    if not ok then
      print(err)
      vim.cmd("cquit!")
    end
    vim.cmd("qa!")
  end),
})

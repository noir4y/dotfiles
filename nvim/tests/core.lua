-- The offline check exercises the config up to the plugin manager boundary.
local function check_deferred_modules(config)
  -- The bundled Lua parser sees literal imports in lazy callbacks and ignores comments.
  local imports = vim.treesitter.query.parse(
    "lua",
    [[
    (function_call
      name: (identifier) @fn
      arguments: (arguments (string content: (string_content) @module))
      (#eq? @fn "require"))
  ]]
  )
  for _, path in ipairs(vim.fn.globpath(config, "lua/**/*.lua", false, true)) do
    local code = table.concat(vim.fn.readfile(path), "\n")
    local root = vim.treesitter.get_string_parser(code, "lua"):parse()[1]:root()
    for id, node in imports:iter_captures(root, code) do
      if imports.captures[id] == "module" then
        local name = vim.treesitter.get_node_text(node, code)
        if name:match("^settings%.") or name:match("^dap%.") then
          local file = vim.fs.joinpath(config, "lua", (name:gsub("%.", "/")))
          assert(
            vim.fn.filereadable(file .. ".lua") == 1 or vim.fn.filereadable(file .. "/init.lua") == 1,
            path .. " requires missing module " .. name
          )
        end
      end
    end
  end
end

local function check_reloads(config)
  local api = vim.api
  local other = api.nvim_create_autocmd({ "BufEnter", "LspAttach" }, { callback = function() end })
  local function counts()
    local result = {}
    for _, cmd in ipairs(api.nvim_get_autocmds({})) do
      result[cmd.event] = (result[cmd.event] or 0) + 1
    end
    return result
  end
  local before = counts()
  for _ = 1, 2 do
    for _, file in ipairs({ "autocmds.lua", "keymaps.lua" }) do
      vim.cmd.luafile(vim.fs.joinpath(config, "lua", file))
      assert(#api.nvim_get_autocmds({ id = other }) == 2, file .. " removed unrelated autocmds")
      assert(vim.deep_equal(counts(), before), file .. " changed autocmd counts")
    end
  end
end

local function check_leader_keys()
  local called, range
  package.loaded.gitsigns = setmetatable({
    setup = function(opts)
      opts.on_attach(vim.api.nvim_get_current_buf())
    end,
  }, {
    __index = function(_, action)
      return function(lines)
        called, range = action, lines
      end
    end,
  })
  require("settings.gitsigns")

  local conflicts = {}
  local maps = vim.list_extend(vim.api.nvim_get_keymap("n"), vim.api.nvim_buf_get_keymap(0, "n"))
  for _, map in ipairs(maps) do
    if map.lhsraw:match("^ [fh].") then
      table.insert(conflicts, vim.fn.keytrans(map.lhsraw))
    end
  end
  assert(#conflicts == 0, "Leader keys waiting for input: " .. table.concat(conflicts, ", "))
  assert(vim.fn.maparg("<Space>h", "n") ~= "")
  assert(vim.fn.maparg("<Space>n", "n") == "", "Unexpected file tree shortcut")
  local pickers = { f = "files", g = "live_grep", b = "buffers", e = "git_status" }
  local fzf = {}
  package.loaded["fzf-lua"] = fzf
  for key, picker in pairs(pickers) do
    local opened = false
    fzf[picker] = function()
      opened = true
    end
    vim.api.nvim_feedkeys(" " .. key, "xt", false)
    assert(opened, "Expected <leader>" .. key .. " to open " .. picker)
  end
  package.loaded["fzf-lua"] = nil

  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three" })
  for key, action in pairs({ s = "stage_hunk", r = "reset_hunk" }) do
    vim.api.nvim_feedkeys(" H" .. key, "xt", false)
    assert(called == action and range == nil)
    vim.api.nvim_feedkeys(vim.keycode("3GVk<Space>H" .. key .. "<Esc>"), "xt", false)
    assert(called == action and vim.deep_equal(range, { 2, 3 }))
  end
end

local function check_lsp_keys()
  local function hover(_, method)
    return method == "textDocument/hover"
  end
  local clients = { { id = 1, name = "one", supports_method = hover } }
  local get_clients = vim.lsp.get_clients
  vim.lsp.get_clients = function()
    return clients
  end
  local function check_builtin_keys()
    for _, key in ipairs({ "gn", "ga", "ge" }) do
      assert(vim.fn.maparg(key, "n") == "", "LSP overrides built-in " .. key)
    end
  end
  local function event(name, id)
    vim.api.nvim_exec_autocmds(name, { data = { client_id = id } })
    check_builtin_keys()
  end

  check_builtin_keys()
  assert(vim.fn.maparg("gh", "n") == "")
  event("LspAttach", 1)
  assert(vim.fn.maparg("gh", "n", false, true).buffer == 1 and vim.fn.maparg("<C-]>", "n") == "")
  clients[2] = { id = 2, name = "two", supports_method = function() return true end }
  event("LspAttach", 2)
  assert(vim.fn.maparg("<C-]>", "n", false, true).buffer == 1)
  vim.keymap.set("n", "<C-]>", "<Nop>", { buf = 0 })
  event("LspDetach", 2)
  clients[2] = nil
  assert(vim.fn.maparg("gh", "n") ~= "", "First hover client is still attached")
  event("LspDetach", 1)
  vim.lsp.get_clients = get_clients
  assert(vim.fn.maparg("gh", "n") == "", "Hover survived the last detach")
  assert(vim.fn.maparg("<C-]>", "n") == "<Nop>", "Detach removed another mapping")
end

local function run()
  local config = vim.fn.stdpath("config")
  vim.opt.runtimepath:prepend(config)
  check_deferred_modules(config)
  for _, path in ipairs({
    "lua/lazy_nvim.lua",
    "tests/directory.lua",
    "tests/smoke.lua",
    "tests/trust.lua",
    "tests/translation.lua",
    "tests/php.lua",
  }) do
    assert(loadfile(vim.fs.joinpath(config, path)))
  end
  package.loaded.lazy_nvim = true
  dofile(vim.fs.joinpath(config, "init.lua"))
  check_reloads(config)
  check_lsp_keys()
  package.loaded["mason.settings"] = { current = { install_root_dir = vim.fn.stdpath("data") .. "/mason" } }
  local tools = require("settings.project-tools")
  assert(not tools.trusted(config), "Project tools should require opt-in")

  -- Before any plugin loads, two LSPs in either order must still get a single request.
  local a, b = { id = 1, name = "one" }, { id = 2, name = "two" }
  local cancelled = {}
  a.requests = {}
  function a:cancel_request(id)
    table.insert(cancelled, id)
  end
  local buf = vim.api.nvim_get_current_buf()
  local get_clients = vim.lsp.get_clients
  local edit = {
    range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 1 } },
    newText = "X",
  }
  local function request_format(clients)
    local requests, reply = {}
    vim.lsp.get_clients = function(filter)
      assert(filter.bufnr == buf and filter.method == "textDocument/formatting")
      return clients
    end
    for _, client in ipairs(clients) do
      client.offset_encoding = "utf-16"
      function client:request(method, _, callback, bufnr)
        assert(bufnr == buf and method == "textDocument/formatting")
        table.insert(requests, self.id)
        reply = callback
        local id = #self.requests + 1
        self.requests[id] = { type = "pending" }
        return true, id
      end
    end
    vim.api.nvim_feedkeys(vim.keycode("<A-f>"), "xt", false)
    assert(vim.deep_equal(requests, { a.id }), "Alt-f must select one stable LSP without none-ls")
    return reply
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "x" })
  local old = request_format({ a, b })
  local latest = request_format({ b, a })
  assert(vim.deep_equal(cancelled, { 1 }), "Alt-f left the previous request running")
  old(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "x", "A superseded response changed the buffer")
  latest(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "X")
  local stale = request_format({ a, b })
  vim.api.nvim_set_current_line("edited")
  stale(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "edited")
  local locked = request_format({ a, b })
  vim.bo.modifiable = false
  locked(nil, { edit })
  vim.bo.modifiable = true
  assert(vim.api.nvim_get_current_line() == "edited")
  local name = vim.fn.tempname() .. ".ts"
  local superseded = request_format({ a, b })
  local saving = request_format({ a, b })
  vim.cmd.write(name)
  superseded(nil, { edit })
  saving(nil, { edit })
  assert(
    vim.wait(1000, function()
      local _, notices = vim.fn.execute("messages"):gsub("Alt%-f", "")
      return notices == 1
    end),
    "Expected one Alt-f notification on first write"
  )
  assert(vim.api.nvim_get_current_line() == "edited" and not vim.bo.modified)
  vim.bo.filetype = "typescript"
  local renamed = request_format({ a, b })
  vim.cmd.file(name .. ".bak")
  vim.cmd.file(name)
  renamed(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "edited", "A reply survived a round-trip rename")
  local retyped = request_format({ a, b })
  vim.bo.filetype = "markdown"
  vim.bo.filetype = "typescript"
  retyped(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "edited", "A reply survived a round-trip filetype change")
  local silent = request_format({ a, b })
  vim.cmd("noautocmd setlocal filetype=markdown")
  silent(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "edited", "The old filetype's formatter changed the buffer")
  local abandoned = request_format({ b, a })
  vim.lsp.get_clients = function()
    return {}
  end
  vim.api.nvim_feedkeys(vim.keycode("<A-f>"), "xt", false)
  abandoned(nil, { edit })
  assert(vim.api.nvim_get_current_line() == "edited", "A retry without a formatter left the previous reply active")
  vim.lsp.get_clients = get_clients
  check_leader_keys()
  assert(vim.v.errmsg == "", vim.v.errmsg)
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
  print(err)
  vim.cmd("cquit!")
end
print("Neovim core tests passed")
vim.cmd("qa!")

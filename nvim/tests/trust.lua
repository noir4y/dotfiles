-- Called by smoke.lua in a dedicated process. Use one config across starts, as :lsp restart does.
local format = ...
local tools = require("settings.project-tools")
local exit_code
assert(tools.start_formatter({ "sleep", "0.25" }, { timeout = 50 }, {}, function(result)
  exit_code = result.code
end))
vim.system({ "sleep", "0.45" }):wait()
assert(vim.wait(1000, function()
  return exit_code ~= nil
end))
assert(exit_code == 124, "A synchronous wait let a formatter miss its deadline")

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local parent = assert(vim.uv.fs_realpath(tmp))
local root = parent .. "/project"
local file = root .. "/src/new.ts"
local bin = root .. "/node_modules/.bin/typescript-language-server"
local ts = root .. "/node_modules/typescript"
vim.fn.mkdir(root .. "/src", "p")
vim.fn.mkdir(vim.fs.dirname(bin), "p")
vim.fn.mkdir(ts .. "/lib", "p")
vim.fn.writefile({ "#!/bin/sh", "exit 1" }, bin)
assert(vim.fn.setfperm(bin, "rwx------") == 1)
vim.fn.writefile({ '{"version":"5.0.0"}' }, ts .. "/package.json")
vim.fn.writefile({}, ts .. "/lib/tsserver.js")

local config = { root_dir = root }
local function check_ts(server, tsserver, disabled)
  local start = vim.lsp.rpc.start
  vim.lsp.rpc.start = function(cmd)
    return cmd[1]
  end
  local ok, result = pcall(vim.lsp.config.ts_ls.cmd, {}, config)
  vim.lsp.rpc.start = start
  assert(ok, result)
  assert(result == server, "Unexpected language server")
  assert(config.init_options.tsserver.path == tsserver, "Unexpected tsserver")
  assert(config.init_options.disableAutomaticTypingAcquisition == disabled)
end

local mason_server = tools.mason .. "/bin/typescript-language-server"
local mason_ts = tools.mason .. "/packages/typescript-language-server/node_modules/typescript/lib/tsserver.js"
local package_field = tools.package_field
tools.package_field = function() end
local id = vim.lsp.start({ name = "ts_ls", cmd = vim.lsp.config.ts_ls.cmd, root_dir = root }, { attach = false })
tools.package_field = package_field
assert(not id, "Started TypeScript without a valid tsserver")

check_ts(mason_server, mason_ts, true)
vim.cmd("TrustProject " .. vim.fn.fnameescape(root))
check_ts(bin, ts .. "/lib/tsserver.js", false)
vim.fn.writefile({ "{}" }, ts .. "/package.json")
check_ts(bin, mason_ts, false)
vim.fn.writefile({ '{"version":"5.0.0"}' }, ts .. "/package.json")
assert(vim.uv.fs_rename(root .. "/node_modules", parent .. "/node_modules"))
check_ts(mason_server, mason_ts, false)
assert(vim.uv.fs_symlink(parent .. "/node_modules", root .. "/node_modules"))
check_ts(mason_server, mason_ts, false)

local function open_buffer(path)
  vim.cmd.edit(path)
  assert(
    vim.wait(10000, function()
      return #vim.lsp.get_clients({ bufnr = 0, name = "null-ls", method = "textDocument/formatting" }) > 0
    end),
    "Missing formatter for " .. path
  )
end

local function check_format(input, expected, pending)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { input })
  format("null-ls", pending)
  local actual = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(actual == expected, "Expected " .. expected .. ", got " .. actual)
end

local input = "const x={n:1}"
vim.fn.writefile({ input }, file)
open_buffer(file)
local function check_prettier(expected)
  check_format(input, expected)
end

vim.fn.writefile({ "module.exports = { semi: false }" }, parent .. "/prettier.config.cjs")
vim.cmd("TrustProject " .. vim.fn.fnameescape(parent .. "/node_modules"))
local mason = tools.mason
tools.mason = parent .. "/mason"
vim.fn.mkdir(tools.mason .. "/bin", "p")
vim.fn.writefile({
  "#!/bin/sh",
  'case " $* " in *" --no-config "*) ;; *) exit 1 ;; esac',
  'case " $* " in *" --no-editorconfig "*) ;; *) exit 1 ;; esac',
  "exec " .. vim.fn.shellescape(mason .. "/bin/prettier") .. ' "$@"',
}, tools.mason .. "/bin/prettier")
assert(vim.fn.setfperm(tools.mason .. "/bin/prettier", "rwx------") == 1)
check_prettier("const x = { n: 1 };")
tools.mason = mason
vim.cmd("TrustProject " .. vim.fn.fnameescape(root))
check_prettier("const x = { n: 1 };")
assert(vim.uv.fs_symlink(parent .. "/prettier.config.cjs", root .. "/prettier.config.cjs"))
check_prettier("const x = { n: 1 };")

vim.fn.writefile({ '{"semi":false}' }, root .. "/.prettierrc")
vim.fn.writefile({ "name: project" }, root .. "/package.yaml")
check_prettier("const x = { n: 1 }")
vim.fn.writefile({ "name: src" }, root .. "/src/package.yaml")
check_prettier("const x = { n: 1 }")
vim.fn.writefile({ "dependencies:", "  prettier: ^3.0.0" }, root .. "/src/package.yaml")
check_prettier("const x = { n: 1 }")
assert(vim.uv.fs_rename(root .. "/src/package.yaml", parent .. "/package.yaml"))
vim.fn.writefile({ "prettier: { semi: true }" }, parent .. "/package.yaml")
assert(vim.uv.fs_symlink(parent .. "/package.yaml", root .. "/src/package.yaml"))
check_prettier("const x = { n: 1 }")

vim.fn.writefile({ "prettier:", "  bracketSpacing: false" }, root .. "/package.yaml")
check_prettier("const x = {n: 1};")
local prettier = root .. "/src/node_modules/.bin/prettier"
vim.fn.mkdir(vim.fs.dirname(prettier), "p")
vim.fn.writefile({
  "phase=$1",
  'if [ -f "hold-$phase" ] && [ ! -f started ]; then',
  "  trap 'touch stopped-$phase; exit 2' TERM",
  "  touch started",
  '  while [ -f "hold-$phase" ]; do sleep 0.01; done',
  "fi",
}, root .. "/src/hold.sh")
vim.fn.writefile({
  "#!/bin/sh",
  '[ "$PWD" = ' .. vim.fn.shellescape(root .. "/src") .. " ] || exit 1",
  "phase=format",
  '[ "$1" != --find-config-path ] || phase=discovery',
  'echo "$phase" >> calls',
  'sh ./hold.sh "$phase" || exit 2',
  'if [ -f "fail-$phase" ]; then echo partial; echo failed >&2; exit 2; fi',
  'if [ -f "timeout-$phase" ]; then echo partial; sh -c "sleep 7; touch escaped" & exit 0; fi',
  "cd .. || exit 1",
  "exec " .. vim.fn.shellescape(tools.mason .. "/bin/prettier") .. ' "$@"',
}, prettier)
assert(vim.fn.setfperm(prettier, "rwx------") == 1)
check_format("   ", "   ")
check_prettier("const x = {n: 1};")
local function while_waiting(phase, text, expected, action)
  local hold, started = root .. "/src/hold-" .. phase, root .. "/src/started"
  vim.fn.writefile({}, hold)
  check_format(text, expected, function()
    assert(
      vim.wait(1000, function()
        return vim.fn.filereadable(started) == 1
      end),
      "Alt-f blocked during " .. phase
    )
    action()
    assert(vim.uv.fs_unlink(hold))
    assert(vim.uv.fs_unlink(started))
  end)
end
while_waiting("discovery", input, "const x = {n: 1};", function()
  vim.api.nvim_feedkeys("0l", "xt", false)
  assert(vim.fn.col(".") == 2)
end)
while_waiting("format", input, "const x={n:2}", function()
  vim.api.nvim_feedkeys("0f1r2", "xt", false)
end)
local manifest = root .. "/src/package.yaml"
local calls = root .. "/src/calls"
assert(vim.uv.fs_rename(manifest, manifest .. ".link"))
vim.fn.writefile({ "name: src" }, manifest)
vim.fn.writefile({}, calls)
while_waiting("discovery", input, "const x={n:2}", function()
  vim.api.nvim_feedkeys("0f1r2", "xt", false)
end)
assert(vim.deep_equal(vim.fn.readfile(calls), { "discovery" }), "A stale request kept searching parent manifests")
assert(vim.uv.fs_rename(manifest .. ".link", manifest))
local function check_failure(action, ...)
  local notify, messages = vim.notify, {}
  vim.notify = function(message, level, ...)
    local formatter = message:find("Prettier", 1, true) or message:find("StyLua", 1, true)
    if message == "Formatting timed out" or (formatter and level == vim.log.levels.ERROR) then
      table.insert(messages, message)
    else
      notify(message, level, ...)
    end
  end
  local ok, err = pcall(action, ...)
  vim.notify = notify
  assert(ok, err)
  assert(#messages == 1, "Expected one formatting error, got " .. vim.inspect(messages))
end

local function check_retry(phase, text, expected)
  while_waiting(phase, text, expected, function()
    format("null-ls")
    local stopped = root .. "/src/stopped-" .. phase
    assert(
      vim.wait(1000, function()
        return vim.fn.filereadable(stopped) == 1
      end),
      "Retry left the previous " .. phase .. " running"
    )
    assert(vim.uv.fs_unlink(stopped))
  end)
end

for _, phase in ipairs({ "discovery", "format" }) do
  check_retry(phase, input, "const x = {n: 1};")
  while_waiting(phase, input, input, function()
    vim.cmd("TrustProject " .. vim.fn.fnameescape(parent .. "/node_modules"))
  end)
  vim.cmd("TrustProject " .. vim.fn.fnameescape(root))
end

do
  local notify, messages = vim.notify, {}
  vim.notify = function(message, ...)
    if message:find("Alt-f", 1, true) then
      table.insert(messages, message)
    else
      notify(message, ...)
    end
  end
  local text = "const x={n:3}"
  local function check_saved()
    assert(not vim.bo.modified and vim.deep_equal(vim.fn.readfile(file, "b"), { text, "" }))
  end
  while_waiting("format", text, text, function()
    vim.cmd.write()
    check_saved()
  end)
  check_saved()
  assert(#messages == 1 and messages[1]:find("cancel"), "Expected one Alt-f cancellation, got " .. vim.inspect(messages))
  format("null-ls")
  assert(vim.api.nvim_get_current_line() == "const x = {n: 3};" and vim.bo.modified)
  assert(vim.deep_equal(vim.fn.readfile(file, "b"), { text, "" }))
  format("null-ls")
  vim.cmd.write()
  while_waiting("format", input, "const x = {n: 1};", function()
    vim.cmd.new()
    vim.api.nvim_set_current_line("other")
    vim.cmd.write(vim.fn.tempname())
    vim.cmd.bwipeout()
  end)
  vim.notify = notify
  assert(#messages == 1, "Unexpected Alt-f cancellation after a completed or unrelated write")
end

for _, failure in ipairs({ "fail-discovery", "timeout-discovery", "fail-format", "timeout-format" }) do
  local marker = root .. "/src/" .. failure
  vim.fn.writefile({}, marker)
  check_failure(check_prettier, input)
  assert(vim.uv.fs_unlink(marker))
  check_prettier("const x = {n: 1};")
  assert(vim.fn.filereadable(root .. "/src/escaped") == 0, "A child outlived the formatter timeout")
end
assert(vim.fn.setfperm(root .. "/package.yaml", "---------") == 1)
if vim.fn.filereadable(root .. "/package.yaml") == 0 then
  check_failure(check_prettier, input)
end
assert(vim.fn.setfperm(root .. "/package.yaml", "rw-------") == 1)
check_prettier("const x = {n: 1};")

vim.fn.writefile({ '{"name":"project"}' }, root .. "/package.json")
check_prettier("const x = {n: 1};")
vim.fn.writefile({ '{"prettier":null}' }, root .. "/package.json")
check_prettier("const x = {n: 1};")
vim.fn.writefile({ '{"prettier":{"semi":false,"bracketSpacing":false}}' }, root .. "/package.json")
check_prettier("const x = {n: 1}")
vim.fn.writefile({ "src/new.ts" }, root .. "/.prettierignore")
check_prettier(input)

while_waiting("format", input, "replacement", function()
  local original = vim.api.nvim_get_current_buf()
  vim.cmd.enew()
  vim.api.nvim_set_current_line("replacement")
  vim.api.nvim_buf_delete(original, { force = true })
end)
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
  if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "nofile" then
    assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= input, "Formatter kept a copy of the closed buffer")
  end
end

open_buffer(root .. "/src/view.tsx")
local jsx = 'const x=<div title="jsx">{"js"}</div>'
local defaults = "const x = <div title='jsx'>{'js'}</div>;"
vim.fn.writefile({ "{}" }, root .. "/src/.prettierrc")
check_format(jsx, defaults)
vim.fn.writefile({ '{"singleQuote":false}' }, root .. "/src/.prettierrc")
check_format(jsx, [[const x = <div title='jsx'>{"js"}</div>;]])
vim.fn.writefile({ '{"singleQuote":false,"jsxSingleQuote":false}' }, root .. "/src/.prettierrc")
check_format(jsx, 'const x = <div title="jsx">{"js"}</div>;')
vim.cmd("TrustProject " .. vim.fn.fnameescape(parent .. "/node_modules"))
check_format(jsx, defaults)

vim.cmd("TrustProject " .. vim.fn.fnameescape(root))
open_buffer(root .. "/src/main.lua")
local lua = "local function f() return 1 end"
local spaces = "local function f()\n  return 1\nend"
tools.mason = parent .. "/mason"
local stylua = tools.mason .. "/bin/stylua"
vim.fn.writefile({
  "#!/bin/sh",
  "cd " .. vim.fn.shellescape(root .. "/src") .. " || exit 1",
  "sh ./hold.sh stylua || exit 2",
  "exec " .. vim.fn.shellescape(mason .. "/bin/stylua") .. ' "$@"',
}, stylua)
assert(vim.fn.setfperm(stylua, "rwx------") == 1)
check_retry("stylua", lua, spaces)
tools.mason = mason
check_format(lua, spaces)
vim.fn.writefile({ 'indent_type = "Spaces"', "indent_width = 4" }, root .. "/stylua.toml")
check_format(lua, "local function f()\n    return 1\nend")
local nested = root .. "/src/.stylua.toml"
vim.fn.writefile({ 'indent_type = "Tabs"' }, nested)
check_format(lua, "local function f()\n\treturn 1\nend")

local external = parent .. "/stylua.toml"
assert(vim.uv.fs_rename(nested, root .. "/tabs.toml"))
vim.fn.writefile({ 'quote_style = "ForceSingle"' }, external)
assert(vim.uv.fs_symlink(external, nested))
check_format(lua, "local function f()\n    return 1\nend")
vim.fn.writefile({ "invalid toml" }, external)
check_format(lua, "local function f()\n    return 1\nend")

assert(vim.uv.fs_unlink(root .. "/stylua.toml"))
check_format(lua, spaces)
vim.fn.writefile({ "[src/*.lua]", "indent_size = 5" }, root .. "/.editorconfig")
check_format(lua, "local function f()\n     return 1\nend")
assert(vim.uv.fs_unlink(nested))
vim.fn.writefile({ 'quote_style = "ForceSingle"' }, external)
check_format('local x="line"', 'local x = "line"')
vim.fn.writefile({ "[*.lua]", "quote_type = single" }, root .. "/src/.editorconfig")
check_format('local function f() return "line" end', "local function f()\n     return 'line'\nend")

local literal = root .. "/src/$STYLUA_TEST"
assert(vim.fn.mkdir(literal) == 1)
vim.api.nvim_buf_set_name(0, literal .. "/$STYLUA_TEST.lua")
vim.env.STYLUA_TEST = "expanded"
vim.fn.writefile({ "[$STYLUA_TEST.lua]", "indent_size = 3" }, literal .. "/.editorconfig")
check_format(lua, "local function f()\n   return 1\nend")
vim.env.STYLUA_TEST = nil

local symlink = vim.uv.fs_symlink
vim.uv.fs_symlink = function()
  return nil, "ENOSPC"
end
check_failure(check_format, lua, lua)
vim.uv.fs_symlink = symlink
check_format(lua, "local function f()\n   return 1\nend")

assert(vim.uv.fs_symlink(external, root .. "/src/stylua.toml"))
assert(vim.uv.fs_symlink("../tabs.toml", nested))
check_format(lua, "local function f()\n\treturn 1\nend")
vim.cmd("TrustProject " .. vim.fn.fnameescape(parent .. "/node_modules"))
check_format(lua, spaces)

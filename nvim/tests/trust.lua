-- Called by smoke.lua in a dedicated process. Use one config across starts, as :lsp restart does.
local tools = require("settings.project-tools")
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

local null_ls = require("null-ls")
local method = null_ls.methods.FORMATTING
local source = null_ls.get_source({ filetype = "typescript", method = method })[1]
local function check_prettier(expected)
  local args = source.generator.opts.args({ bufname = file, method = method })
  for i, arg in ipairs(args) do
    if arg == "$FILENAME" then
      args[i] = file
    end
  end
  local cmd = vim.list_extend({ tools.mason .. "/bin/prettier" }, args)
  local result = vim.system(cmd, { cwd = root .. "/src", stdin = "const x=1\n", timeout = 4000 }):wait()
  assert(result.code == 0, result.stderr)
  assert(result.stdout == expected, "Unexpected Prettier output " .. result.stdout)
end

vim.fn.writefile({ "module.exports = { semi: false }" }, parent .. "/prettier.config.cjs")
check_prettier("const x = 1;\n")
assert(vim.uv.fs_symlink(parent .. "/prettier.config.cjs", root .. "/prettier.config.cjs"))
check_prettier("const x = 1;\n")
vim.fn.writefile({ '{"prettier":{"semi":false}}' }, root .. "/package.json")
check_prettier("const x = 1\n")
vim.fn.writefile({ "src/new.ts" }, root .. "/.prettierignore")
check_prettier("const x=1\n")

-- Run with nvim -l nvim/tests/verify.lua [--core]. Never source the linked configuration.
local fn, join = vim.fn, vim.fs.joinpath
assert(fn.has("nvim-0.12") == 1, "Neovim 0.12 or newer is required")
assert(#arg == 0 or (#arg == 1 and arg[1] == "--core"), "Usage: nvim -l nvim/tests/verify.lua [--core]")
local root = assert(vim.fs.root(arg[0], ".git"), "Run the verifier from a dotfiles checkout")
local tmp = fn.tempname()
assert(fn.mkdir(tmp, "p", 448) == 1)

local function git(args, stdin)
  local opts = {
    cwd = root,
    stdin = stdin,
    env = { GIT_NO_LAZY_FETCH = "1", GIT_ALLOW_PROTOCOL = "file" },
  }
  local result = vim.system(vim.list_extend({ "git" }, args), opts):wait()
  if result.code ~= 0 or result.signal ~= 0 then
    error(result.stderr ~= "" and result.stderr or result.stdout)
  end
  return result.stdout
end

-- A clean index alone can't detect a missing git add. Refuse ambiguous local inputs.
local pending = git({ "ls-files", "--modified", "--others", "--exclude-standard", "--", "nvim", "logo.txt" })
assert(pending == "", "Review unstaged or untracked files before verifying the index:\n" .. pending)
git({ "diff", "--cached", "--check", "--", "nvim" })
local paths = git({ "ls-files", "-z", "--", "nvim", "logo.txt" })
git({ "checkout-index", "--prefix=" .. tmp .. "/", "--stdin", "-z" }, paths)
for file in paths:gmatch("[^%z]+") do
  local path = join(tmp, file)
  assert(vim.uv.fs_lstat(path).type == "file", "Expected an ordinary file in the snapshot: " .. file)
  if vim.endswith(file, ".lua") then
    assert(loadfile(path))
  end
end
local lock = vim.json.decode(table.concat(fn.readfile(join(tmp, "nvim/lazy-lock.json")), "\n"))
assert(lock["lazy.nvim"], "Missing lazy.nvim in lazy-lock.json")

-- Give child processes only the exported configuration and disposable user state.
local env = {
  PATH = vim.env.PATH,
  LANG = "en_US.UTF-8",
  HOME = join(tmp, "home"),
  TMPDIR = tmp,
  XDG_CONFIG_HOME = tmp,
  XDG_DATA_HOME = join(tmp, "data"),
  XDG_STATE_HOME = join(tmp, "state"),
  XDG_CACHE_HOME = join(tmp, "cache"),
  NVIM_LOG_FILE = join(tmp, "nvim.log"),
  GIT_ALLOW_PROTOCOL = "file",
}
assert(fn.mkdir(env.HOME) == 1)
local function check(name, full, ...)
  local cmd = { vim.v.progpath, "--headless", "-i", "NONE" }
  if full then
    -- Don't let the integration suite refresh Mason's registry or install missing tools.
    vim.list_extend(cmd, {
      "--cmd",
      [[lua package.preload["mason-null-ls.ensure_installed"] = function() return function() end end]],
      "-c",
      [[lua require("mason.settings").set({ registry_cache = { refresh = false } })]],
    })
  else
    vim.list_extend(cmd, { "-u", "NONE" })
  end
  local path = "nvim/tests/" .. name .. ".lua"
  assert(fn.filereadable(join(tmp, path)) == 1, "Missing from Git: " .. path)
  vim.list_extend(cmd, { "-c", "luafile " .. path })
  vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { cwd = tmp, clear_env = true, env = env, timeout = 60000 }):wait()
  local output = result.stdout .. result.stderr
  -- An early error or :quit can still produce exit status zero.
  local marker = "Neovim " .. name .. " tests passed"
  assert(result.code == 0 and result.signal == 0 and output:find(marker, 1, true), path .. " failed\n" .. output)
  print(marker)
end

local function check_register(expected, ...)
  local cmd = {
    vim.v.progpath,
    "--headless",
    "--noplugin",
    "--cmd",
    "lua package.loaded.lazy_nvim = true",
    "-c",
    "set clipboard=",
    ...,
  }
  vim.list_extend(cmd, { "-c", [[lua print(vim.inspect(vim.fn.getreg("0")))]], "-c", "qa!" })
  local result = vim.system(cmd, { cwd = tmp, clear_env = true, env = env, timeout = 60000 }):wait()
  local output = vim.trim(result.stdout .. result.stderr)
  assert(result.code == 0 and result.signal == 0, output)
  assert(output == vim.inspect(expected .. "\n"), "Expected register 0 to contain " .. expected .. ", got " .. output)
end

check("core")
check("privacy")

local ordinary, protected = "ordinary yank", "DEMO_YANK_LINE=synthetic"
fn.writefile({ ordinary }, join(tmp, "ordinary.txt"))
fn.writefile({ protected }, join(tmp, ".env.local"))
check_register(ordinary, "ordinary.txt", "-c", "normal! yy")
check_register(ordinary)
check_register(protected, ".env.local", "-c", "normal! yy")
check_register(ordinary)
check_register(protected, ".env.local", "-c", "normal! yy", "-c", "edit ordinary.txt")
check_register(ordinary)
check_register(protected, "-i", "custom.shada", ".env.local", "-c", "normal! yy")
check_register(protected, "-i", "custom.shada")
check_register(protected, "--cmd", "set shada='50", ".env.local", "-c", "normal! yy")
check_register(protected)
print("Neovim ShaDa tests passed")

if arg[1] == "--core" then
  return
end

-- Reuse installed dependencies without picking up another init.lua or a stale Lua cache.
local data = fn.stdpath("data")
local mismatches = {}
for name, spec in vim.spairs(lock) do
  assert(name:match("^[%w_%.%-]+$") and name ~= "." and name ~= "..", "Invalid plugin name in lazy-lock.json")
  local plugin = join(data, "lazy", name)
  local head = vim.trim(git({ "-C", plugin, "rev-parse", "HEAD" }))
  if head ~= spec.commit then
    table.insert(mismatches, string.format("%s: expected lock %s, actual HEAD %s", name, spec.commit, head))
  end
end
assert(
  #mismatches == 0,
  "Review these differences from lazy-lock.json before running :Lazy restore.\n" .. table.concat(mismatches, "\n")
)

local dest = join(env.XDG_DATA_HOME, "nvim")
for name, spec in pairs(lock) do
  -- Use the pinned sources. lazy.nvim treats symlinks to individual plugins as missing.
  local plugin = join(data, "lazy", name)
  local target = join(dest, "lazy", name)
  assert(fn.mkdir(target, "p") == 1)
  local archive = git({ "-C", plugin, "archive", "--format=tar", spec.commit })
  local unpacked = vim.system({ "tar", "-xf", "-" }, { cwd = target, stdin = archive }):wait()
  assert(unpacked.code == 0, unpacked.stderr)
end
-- Keep automatic parser installation away from the user's site directory.
local site = join(dest, "site")
assert(fn.mkdir(site, "p") == 1)
for _, name in ipairs({ "parser", "parser-info" }) do
  local copied = vim.system({ "cp", "-R", join(data, "site", name), site }):wait()
  assert(copied.code == 0, copied.stderr)
end
-- Tree-sitter normally links queries to its checkout. Follow the exported commit instead.
local queries = join(site, "queries")
assert(fn.mkdir(queries) == 1)
for name, kind in vim.fs.dir(join(data, "site/queries")) do
  local installed = join(data, "site/queries", name)
  local bundled = join("lazy/nvim-treesitter/runtime/queries", name)
  local target = installed
  if kind == "link" and vim.uv.fs_realpath(installed) == vim.uv.fs_realpath(join(data, bundled)) then
    target = join(dest, bundled)
  end
  assert(vim.uv.fs_symlink(target, join(queries, name)))
end
assert(fn.mkdir(join(dest, "mason")) == 1)
for _, name in ipairs({ "bin", "packages" }) do
  local source = join(data, "mason", name)
  assert(fn.isdirectory(source) == 1, "Missing Mason directory: " .. source)
  assert(vim.uv.fs_symlink(source, join(dest, "mason", name)))
end
check("smoke", true)
check("directory", true, "nvim/tests")

for _, dir in ipairs({ "one", "two", "three" }) do
  assert(fn.mkdir(join(tmp, dir)) == 1)
  fn.writefile({ dir .. " content" }, join(tmp, dir, "demo.txt"))
  fn.writefile({}, join(tmp, dir, "only-" .. dir .. ".txt"))
end
fn.writefile({ "last file" }, join(tmp, "two", "z-last.txt"))
fn.writefile({ "old content" }, join(tmp, "old.txt"))
check("directory", true, "one", "two")
check("directory", true, "one", "two", "three")
check("directory", true, "one")
check("directory", true, "-O", "one", "two")
check("directory", true, "-O", "one", "one")
check("directory", true, "-p", "one", "two")
check("directory", true, "-O", "old.txt", "one")
if fn.has("nvim-0.13") == 0 then
  check("directory", true, "+NvimTreeToggle", "nvim/tests")
  local close_keys = {
    "<Space>n",
    "q",
    ":NvimTreeClose<CR>",
    ":NvimTreeToggle<CR>",
    ":NvimTreeFindFileToggle<CR>",
    ":NvimTreeFindFileToggle!<CR>",
  }
  for _, keys in ipairs(close_keys) do
    check("directory", true, "+let g:close_tree_keys = '" .. keys .. "'", "one", "two")
  end
  check("directory", true, "+let g:close_tree_keys = 'q'", "one", "two", "three")
  check("directory", true, "-p", "old.txt", "one")
end

local fn, join = vim.fn, vim.fs.joinpath
local root = assert(vim.fs.root(arg[0], ".git"))
local lock = vim.json.decode(table.concat(fn.readfile(join(root, "nvim/lazy-lock.json")), "\n"))
local data = fn.tempname()
local lazy = join(data, "nvim/lazy")
assert(fn.mkdir(lazy, "p") == 1)

-- Use the dotfiles checkout as a wrong HEAD for every plugin without touching installed copies.
local head = vim.trim(vim.system({ "git", "rev-parse", "HEAD" }, { cwd = root }):wait().stdout)
for name in pairs(lock) do
  assert(name:match("^[%w_%.%-]+$"))
  assert(vim.uv.fs_symlink(root, join(lazy, name)))
end

local result = vim.system({ vim.v.progpath, "-l", "nvim/tests/verify.lua" }, {
  cwd = root,
  env = { XDG_DATA_HOME = data, NVIM_APPNAME = "nvim" },
}):wait()
local output = result.stdout .. result.stderr
assert(result.code ~= 0 and output:find(":Lazy restore", 1, true), output)
for name, spec in pairs(lock) do
  assert(output:find(name .. ": expected lock " .. spec.commit .. ", actual HEAD " .. head, 1, true), output)
end
print("Neovim lock tests passed")

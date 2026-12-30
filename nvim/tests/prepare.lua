local data = vim.fn.stdpath("data")
assert(vim.env.RUNNER_TEMP and data == vim.env.RUNNER_TEMP .. "/nvim-data/nvim", "Use the CI data directory")

local repositories = { ["lazy.nvim"] = "folke/lazy.nvim" }
local function collect(specs)
  for _, spec in ipairs(specs) do
    local repo = type(spec) == "string" and spec or spec[1]
    repositories[vim.fs.basename(repo)] = repo
    if type(spec) == "table" and spec.dependencies then
      collect(spec.dependencies)
    end
  end
end
collect(dofile("nvim/lua/plugins.lua"))

local function git(...)
  local result = vim.system({ "git", ... }):wait()
  assert(result.code == 0 and result.signal == 0, result.stderr)
end

local lock = vim.json.decode(table.concat(vim.fn.readfile("nvim/lazy-lock.json"), "\n"))
for name, spec in vim.spairs(lock) do
  local repo = assert(repositories[name], "Missing repository for " .. name)
  local dir = vim.fs.joinpath(data, "lazy", name)
  print("Fetching " .. repo .. " at " .. spec.commit)
  git("init", "-q", dir)
  git("-C", dir, "fetch", "--depth=1", "https://github.com/" .. repo .. ".git", spec.commit)
  git("-C", dir, "checkout", "-q", "--detach", spec.commit)
end

vim.opt.rtp:prepend(vim.fs.joinpath(data, "lazy/nvim-treesitter"))
assert(dofile("nvim/lua/settings/treesitter.lua"):wait(300000), "Tree-sitter parser installation failed")

vim.opt.rtp:prepend(vim.fs.joinpath(data, "lazy/mason.nvim"))
require("mason").setup({ registries = { "github:mason-org/mason-registry@2026-12-30-beefy-rule" } })
vim.cmd(
  "MasonInstall --quiet lua-language-server typescript-language-server intelephense stylua prettier phpcbf php-debug-adapter"
)

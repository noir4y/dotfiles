require("mason").setup()

local null_ls = require("null-ls")
local mason_null_ls = require("mason-null-ls")
local utils = require("null-ls.utils")

mason_null_ls.setup({
  ensure_installed = { "stylua", "prettier", "phpcbf" },
  automatic_installation = false,
})

local phpcs_filenames = { ".phpcs.xml", "phpcs.xml", ".phpcs.xml.dist", "phpcs.xml.dist" }
local home = vim.fn.expand("~")
local global_phpcs_rules = vim.fs.joinpath(home, ".codesniffer", "phpcs.xml")

local function find_phpcs_rules(bufname)
  local root = vim.fs.root(bufname, ".git") or vim.fs.root(bufname, "composer.json")
  local rules = vim.fs.find(phpcs_filenames, {
    path = vim.fs.dirname(bufname),
    upward = true,
    stop = root and vim.fs.dirname(root),
    type = "file",
  })[1]
  return rules, root
end

local function resolve_phpcbf(params, done)
  local rules, root = find_phpcs_rules(vim.api.nvim_buf_get_name(params.bufnr))
  if rules then
    for dir in vim.fs.parents(rules) do
      local executable = vim.fs.joinpath(dir, "vendor", "bin", "phpcbf")
      if vim.fn.executable(executable) == 1 then
        return done(executable)
      end
      if not root or dir == root then
        break
      end
    end
  end

  done("phpcbf")
end

null_ls.setup({
  root_dir = utils.root_pattern("composer.json", "package.json", "Makefile", ".git"),
  sources = {
    null_ls.builtins.formatting.stylua.with({
      extra_args = {
        "--indent-type",
        "Spaces",
        "--indent-width",
        "2",
      },
    }),
    null_ls.builtins.formatting.prettier.with({
      extra_args = { "--single-quote", "--jsx-single-quote" },
      prefer_local = "node_modules/.bin",
    }),
    null_ls.builtins.formatting.phpcbf.with({
      dynamic_command = resolve_phpcbf,
      extra_args = function(params)
        local rules = find_phpcs_rules(params.bufname)
        if not rules and vim.fn.filereadable(global_phpcs_rules) == 1 then
          rules = global_phpcs_rules
        end
        return rules and { "--standard=" .. rules } or {}
      end,
      cwd = function(params)
        local rules = find_phpcs_rules(params.bufname)
        return rules and vim.fs.dirname(rules) or home
      end,
    }),
  },
})

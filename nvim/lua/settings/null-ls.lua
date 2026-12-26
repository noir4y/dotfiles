local null_ls = require("null-ls")
local tools = require("settings.project-tools")
local utils = require("null-ls.utils")

require("mason-null-ls").setup({
  ensure_installed = { "stylua", "prettier", "phpcbf" },
  automatic_installation = false,
})

local phpcs_filenames = { ".phpcs.xml", "phpcs.xml", ".phpcs.xml.dist", "phpcs.xml.dist" }
local home = vim.fn.expand("~")
local global_phpcs_rules = vim.fs.joinpath(home, ".codesniffer", "phpcs.xml")
local local_bins = { prettier = "node_modules/.bin", phpcbf = "vendor/bin" }

local function formatter(name, bufnr)
  if local_bins[name] then
    return tools.command(vim.api.nvim_buf_get_name(bufnr), local_bins[name], name)
  end
  return vim.fs.joinpath(tools.mason, "bin", name)
end

-- PHPCBF can emit fatal errors on stdout and stderr together. Only apply successful output.
local function format_php(params, done)
  local rules = tools.find(params.bufname, phpcs_filenames)
  local standard = rules or (vim.fn.filereadable(global_phpcs_rules) == 1 and global_phpcs_rules or "PSR12")
  local cmd = {
    formatter("phpcbf", params.bufnr),
    "-q",
    "-d",
    "display_errors=stderr",
    "--stdin-path=" .. params.bufname,
    "--standard=" .. standard,
    -- PHPCBF 4 otherwise reports exit 2 for non-fixable issues like long lines.
    "--runtime-set",
    "ignore_non_auto_fixable_on_exit",
    "1",
    "-",
  }
  local opts = {
    cwd = rules and vim.fs.dirname(rules) or home,
    stdin = utils.join_at_newline(params.bufnr, params.content),
    timeout = 4000,
  }
  -- Preserve the opening tag and any HTML before it, including in <?= templates.
  local prefix = opts.stdin:match("^(.-<%?[%a=]+)")
  if not prefix then
    return done()
  end
  local function on_exit(result)
    -- PHPCBF 3 reports a successful fix with status 1.
    if
      (result.code ~= 0 and result.code ~= 1)
      or result.signal ~= 0
      or result.stderr ~= ""
      or not vim.startswith(result.stdout, prefix)
    then
      local message = "PHPCBF failed (exit " .. result.code .. "). Check the coding standard and PHP runtime."
      vim.notify(message, vim.log.levels.ERROR)
      return done()
    end
    done({ { text = result.stdout } })
  end
  if not pcall(vim.system, cmd, opts, vim.schedule_wrap(on_exit)) then
    vim.notify("Could not start PHPCBF. Check the executable and PHP runtime.", vim.log.levels.ERROR)
    done()
  end
end

null_ls.setup({
  root_dir = utils.root_pattern("composer.json", "package.json", "Makefile", ".git"),
  sources = {
    null_ls.builtins.formatting.stylua.with({
      command = formatter("stylua"),
      extra_args = function(params)
        local args = { "--indent-type", "Spaces", "--indent-width", "2" }
        if not tools.trusted(params.bufname) then
          vim.list_extend(args, { "--config-path", "/dev/null", "--no-editorconfig" })
        end
        return args
      end,
    }),
    null_ls.builtins.formatting.prettier.with({
      dynamic_command = function(params, done)
        done(formatter("prettier", params.bufnr))
      end,
      cwd = function(params)
        return tools.trusted(params.bufname) and vim.fs.dirname(params.bufname) or home
      end,
      extra_args = function(params)
        local args = { "--single-quote", "--jsx-single-quote" }
        if not tools.trusted(params.bufname) then
          vim.list_extend(args, { "--no-config", "--no-editorconfig" })
        else
          -- Keep EditorConfig support without letting Prettier import an ancestor's JS config.
          vim.list_extend(args, { "--config", tools.prettier_config(params.bufname) or "/dev/null" })
          for _, name in ipairs({ ".prettierignore", ".gitignore" }) do
            vim.list_extend(args, { "--ignore-path", tools.find(params.bufname, name) or "/dev/null" })
          end
        end
        return args
      end,
    }),
    {
      name = "phpcbf",
      method = null_ls.methods.FORMATTING,
      filetypes = { "php" },
      generator = { async = true, fn = format_php },
    },
  },
})

local function format()
  local selected
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0, method = "textDocument/formatting" })) do
    if client.name == "null-ls" then
      local source = null_ls.get_source({ filetype = vim.bo.filetype, method = null_ls.methods.FORMATTING })[1]
      if source and vim.fn.executable(formatter(source.name, 0)) == 1 then
        selected = client
        break
      end
    else
      selected = selected or client
    end
  end
  if selected then
    return vim.lsp.buf.format({ id = selected.id, timeout_ms = 5000 })
  end
  vim.notify("No formatter available for " .. vim.bo.filetype, vim.log.levels.WARN)
end

return { format = format }

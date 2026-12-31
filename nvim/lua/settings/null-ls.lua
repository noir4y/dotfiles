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

local function current(params)
  local check = params.lsp_params.is_current
  return not check or check()
end

local function formatter(name, bufnr)
  if local_bins[name] then
    return tools.command(vim.api.nvim_buf_get_name(bufnr), local_bins[name], name)
  end
  return vim.fs.joinpath(tools.mason, "bin", name)
end

-- Protect everything through the first PHP tag. XML processing instructions
-- belong to the template, and the expression after <?= belongs to PHP.
local function php_prefix(text)
  for pos in text:gmatch("<%?()") do
    if text:sub(pos, pos) == "=" then
      return text:sub(1, pos)
    end
    if text:sub(pos, pos + 2):lower() == "php" then
      -- PHP accepts only space, tab, CR, LF or EOF after the long tag.
      local next_char = text:sub(pos + 3, pos + 3)
      if next_char == "" or next_char:match("[ \t\r\n]") then
        return text:sub(1, pos + 2)
      end
    end
  end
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
  -- none-ls adds a synthetic final entry only with both 'eol' and 'fixeol'.
  -- Send the actual buffer lines and its terminator using LF throughout.
  local last = vim.api.nvim_buf_line_count(params.bufnr)
  local eol = vim.bo[params.bufnr].endofline and "\n" or ""
  local opts = {
    cwd = rules and vim.fs.dirname(rules) or home,
    stdin = table.concat(params.content, "\n", 1, last) .. eol,
    timeout = 4000,
  }
  local prefix = php_prefix(opts.stdin)
  if not prefix then
    return done()
  end
  -- End on the final character. Replacing past EOF lets Neovim strip a second
  -- newline after none-ls already removed the file terminator.
  local encoding = require("null-ls.client").get_offset_encoding()
  local end_col = vim.str_utfindex(params.content[last], encoding) + 1
  local function on_exit(result)
    if not current(params) then
      return done()
    end
    -- none-ls strips one trailing newline byte. Neovim restores fileformat on write.
    local output = (result.stdout or ""):gsub("\r\n", "\n")
    -- PHPCBF 3 reports a successful fix with status 1.
    if
      (result.code ~= 0 and result.code ~= 1)
      or result.signal ~= 0
      or result.stderr ~= ""
      or php_prefix(output) ~= prefix
    then
      local message = "PHPCBF failed (exit " .. result.code .. "). Check the coding standard and PHP runtime."
      vim.notify(message, vim.log.levels.ERROR)
      return done()
    end
    -- With 'noeol' a final separator can belong to an actual empty line.
    -- Give none-ls a terminator to consume without removing that separator.
    if eol == "" and params.content[last] == "" and vim.endswith(output, "\n") then
      output = output .. "\n"
    end
    done({ { text = output, end_row = last, end_col = end_col } })
  end
  if not tools.start_formatter(cmd, opts, params.lsp_params, on_exit) then
    vim.notify("Could not start PHPCBF. Check the executable and PHP runtime.", vim.log.levels.ERROR)
    done()
  end
end

local function formatter_generator(opts)
  local function run(params)
    local cmd = { formatter(opts.command, params.bufnr) }
    for _, arg in ipairs(opts.args(params)) do
      table.insert(cmd, arg == "$FILENAME" and params.bufname or tostring(arg))
    end
    local output = tools.run_formatter(cmd, {
      cwd = opts.cwd and opts.cwd(params) or utils.get_root(),
      stdin = utils.join_at_newline(params.bufnr, params.content),
      timeout = 5000,
    }, params.lsp_params)
    if not current(params) or output == "" then
      return
    elseif not output then
      local name = opts.command == "prettier" and "Prettier" or "StyLua"
      vim.notify(name .. " failed. Formatting skipped.", vim.log.levels.ERROR)
      return
    end
    return { { text = output } }
  end
  return { opts = opts, fn = run }
end

local function stylua_args(params)
  local args = { "--indent-type", "Spaces", "--indent-width", "2" }
  local isolated = { "--config-path", "/dev/null", "--no-editorconfig" }
  if not tools.trusted(params.bufname) then
    return vim.list_extend(args, isolated)
  end

  -- vim.fs.find expands environment variables in matches, even in literal directory names.
  local parent = assert(vim.uv.fs_realpath(vim.fs.dirname(params.bufname)))
  local file = vim.fs.joinpath(parent, vim.fs.basename(params.bufname))
  local editor_configs = {}
  local names = { "stylua.toml", ".stylua.toml", ".editorconfig" }
  for dir in vim.fs.parents(file) do
    if not tools.trusted(dir) then
      break
    end
    for _, name in ipairs(names) do
      local path = vim.fs.joinpath(dir, name)
      local stat = vim.uv.fs_stat(path)
      if stat and stat.type == "file" and tools.trusted(path) then
        if name ~= ".editorconfig" then
          return { "--config-path", path }
        end
        table.insert(editor_configs, path)
      end
    end
  end
  if #editor_configs == 0 then
    return vim.list_extend(args, isolated)
  end

  -- An explicit TOML disables EditorConfig. Give StyLua only the trusted hierarchy for its own search.
  local dir = assert(vim.uv.fs_mkdtemp(vim.fn.tempname() .. "-XXXXXX"))
  params.stylua_dir = dir
  local project = assert(vim.uv.fs_realpath(dir)) .. "/project/"
  local base = vim.fs.dirname(editor_configs[#editor_configs]) .. "/"
  local function staged_path(path)
    assert(vim.startswith(path, base))
    return project .. path:sub(#base + 1)
  end
  local input = staged_path(file)
  assert(vim.fn.mkdir(vim.fs.dirname(input), "p") == 1)
  assert(vim.fn.writefile({ "root = true" }, dir .. "/.editorconfig") == 0)
  for _, path in ipairs(editor_configs) do
    assert(vim.uv.fs_symlink(path, staged_path(path)))
  end
  return vim.list_extend(args, { "--stdin-filepath", input })
end

local function stylua_generator(opts)
  local format = formatter_generator(opts).fn
  local function run(params)
    local ok, result = pcall(format, params)
    if params.stylua_dir then
      vim.fn.delete(params.stylua_dir, "rf")
    end
    if ok then
      return result
    end
    if current(params) then
      vim.notify("StyLua failed. Formatting skipped.", vim.log.levels.ERROR)
    end
  end
  return { opts = opts, fn = run }
end

null_ls.setup({
  root_dir = utils.root_pattern("composer.json", "package.json", "Makefile", ".git"),
  sources = {
    null_ls.builtins.formatting.stylua.with({
      factory = stylua_generator,
      args = require("null-ls.helpers").range_formatting_args_factory(
        { "-" },
        "--range-start",
        "--range-end",
        { row_offset = -1, col_offset = -1 }
      ),
      extra_args = stylua_args,
      cwd = function(params)
        return params.stylua_dir
      end,
    }),
    null_ls.builtins.formatting.prettier.with({
      factory = formatter_generator,
      cwd = function(params)
        return params.prettier_config and vim.fs.dirname(params.bufname) or home
      end,
      runtime_condition = function(params)
        if tools.trusted(params.bufname) then
          local ok, config = pcall(tools.prettier_config, params.bufname, params.lsp_params)
          if not current(params) then
            return false
          end
          if not ok then
            vim.notify("Could not determine Prettier configuration. Formatting skipped.", vim.log.levels.ERROR)
            return false
          end
          params.prettier_config = config or "/dev/null"
        end
        return true
      end,
      extra_args = function(params)
        local args = { "--single-quote", "--jsx-single-quote" }
        if not params.prettier_config then
          vim.list_extend(args, { "--no-config", "--no-editorconfig" })
        else
          -- Keep EditorConfig support without letting Prettier import an ancestor's JS config.
          vim.list_extend(args, { "--config", params.prettier_config, "--config-precedence", "file-override" })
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

local function available(buf)
  -- none-ls runs all matching sources sequentially for a single LSP request.
  local sources = require("null-ls.sources").get_available(vim.bo[buf].filetype, null_ls.methods.FORMATTING)
  return #sources == 1 and vim.fn.executable(formatter(sources[1].name, buf)) == 1
end

local function snapshot(buf, params)
  -- none-ls abandons its scratch buffer if the diff source unloads.
  -- Keep a stable URI for the diff and the real buffer for tool selection.
  local api = vim.api
  local copy = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(copy, "alt-f://" .. copy)
  for _, option in ipairs({ "endofline", "fixendofline", "fileformat" }) do
    vim.bo[copy][option] = vim.bo[buf][option]
  end
  api.nvim_buf_set_lines(copy, 0, -1, false, api.nvim_buf_get_lines(buf, 0, -1, false))
  vim.bo[copy].modifiable = false
  api.nvim_buf_call(copy, function()
    vim.cmd.setlocal({ args = { "filetype=" .. vim.bo[buf].filetype }, mods = { noautocmd = true } })
  end)
  params.textDocument.uri = vim.uri and vim.uri.from_buf(copy) or vim.uri_from_bufnr(copy)
  params.bufnr = buf
  return copy
end

return { available = available, snapshot = snapshot }

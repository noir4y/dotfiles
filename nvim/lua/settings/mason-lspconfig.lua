local mason_lspconfig = require("mason-lspconfig")
local cmp_nvim_lsp = require("cmp_nvim_lsp")
local tools = require("settings.project-tools")

mason_lspconfig.setup({
  automatic_enable = false,
  ensure_installed = { "lua_ls", "ts_ls", "intelephense" },
})

local capabilities = cmp_nvim_lsp.default_capabilities(vim.lsp.protocol.make_client_capabilities())

vim.lsp.config("lua_ls", {
  capabilities = capabilities,
  settings = {
    Lua = {
      diagnostics = {
        globals = { "vim" },
      },
    },
  },
})

local tsserver_path = "node_modules/typescript/lib/tsserver.js"
local mason_tsserver = vim.fs.joinpath(tools.mason, "packages/typescript-language-server", tsserver_path)

-- An invalid tsserver setting makes the language server search outside the trusted tree.
local function valid_tsserver(path)
  local manifest = vim.fs.joinpath(vim.fs.dirname(vim.fs.dirname(path)), "package.json")
  if vim.fn.filereadable(path) == 0 or vim.fn.filereadable(manifest) == 0 then
    return false
  end
  if path ~= mason_tsserver and not tools.trusted(manifest) then
    return false
  end
  local version = tools.package_field(manifest, "version")
  return type(version) == "string" and version ~= ""
end

vim.lsp.config("ts_ls", {
  capabilities = capabilities,
  cmd = function(dispatchers, config)
    local root = config.root_dir
    local server = tools.command(root, "node_modules/.bin", "typescript-language-server")
    local tsserver = tools.find(root, {
      tsserver_path,
      ".vscode/pnpify/typescript/lib/tsserver.js",
      ".yarn/sdks/typescript/lib/tsserver.js",
      ".pnpm/sdks/typescript/lib/tsserver.js",
    })
    if tsserver then
      tsserver = vim.uv.fs_realpath(tsserver)
    end
    if not tsserver or vim.fs.basename(tsserver) ~= "tsserver.js" or not valid_tsserver(tsserver) then
      tsserver = mason_tsserver
    end
    if tsserver == mason_tsserver and not valid_tsserver(tsserver) then
      error("Install or reinstall typescript-language-server in Mason to restore tsserver", 0)
    end
    -- :lsp restart reuses the previous config, including initialization options.
    config.init_options = vim.tbl_extend("force", config.init_options or {}, {
      tsserver = { path = tsserver },
      disableAutomaticTypingAcquisition = not tools.trusted(root),
    })
    return vim.lsp.rpc.start({ server, "--stdio" }, dispatchers, { cwd = root })
  end,
})

vim.lsp.config("intelephense", {
  capabilities = capabilities,
  on_attach = function(client)
    client.server_capabilities.documentFormattingProvider = false
    client.server_capabilities.documentRangeFormattingProvider = false
  end,
  settings = {
    intelephense = {
      format = {
        enable = false,
      },
    },
  },
})

vim.lsp.enable("lua_ls")
vim.lsp.enable("ts_ls")
vim.lsp.enable("intelephense")

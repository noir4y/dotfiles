local treesitter = require("nvim-treesitter")
local languages = {
  "vim",
  "dockerfile",
  "fish",
  "typescript",
  "tsx",
  "javascript",
  "json",
  "lua",
  "gitignore",
  "bash",
  "astro",
  "markdown",
  "css",
  "scss",
  "yaml",
  "toml",
  "vue",
  "php",
  "html",
}

-- Installation is asynchronous and skips parsers that are already present.
local installation = treesitter.install(languages, { max_jobs = 4 })

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("TreesitterSetup", { clear = true }),
  callback = function(event)
    local lang = vim.treesitter.language.get_lang(event.match)
    if not vim.list_contains(languages, lang) or not vim.treesitter.language.add(lang) then
      return
    end

    vim.treesitter.start(event.buf, lang)
    if vim.treesitter.query.get(lang, "indents") then
      vim.bo[event.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

return installation

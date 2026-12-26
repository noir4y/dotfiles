local handle_directories = vim.fn.exists("#nvim.dir#BufEnter") == 0

if handle_directories then
  -- The first toggle can load this plugin after the directory's BufEnter.
  -- Its first explorer is initialized from the current window's cwd.
  local initial = vim.api.nvim_buf_get_name(0)
  if vim.fn.isdirectory(initial) == 1 then
    vim.cmd.lcd({ args = { initial }, magic = { file = false, bar = false } })
  end

  -- Run before nvim-tree reuses the current window for a directory. Its
  -- in-place open changes the local cwd but can reuse the last explorer root.
  vim.api.nvim_create_autocmd({ "BufEnter", "BufNewFile" }, {
    group = vim.api.nvim_create_augroup("FileTreeDirectory", { clear = true }),
    callback = function(event)
      local path = vim.api.nvim_buf_get_name(event.buf)
      if vim.fn.isdirectory(path) == 1 then
        require("nvim-tree.api").tree.change_root(path)
      end
    end,
  })
end

require("nvim-tree").setup({
  -- lazy.nvim disables netrwPlugin. Keep directory handling without clearing
  -- its FileExplorer group, which does not exist on Neovim 0.12.
  disable_netrw = true,
  hijack_netrw = false,
  -- The built-in browser owns read-only directory buffers, even those opened
  -- before nvim-tree loaded. Keep :NvimTreeToggle independent of that listing.
  hijack_directories = { enable = handle_directories },
  respect_buf_cwd = true,
  sort = { sorter = "extension" },
  update_focused_file = {
    enable = true,
    update_root = { enable = true },
  },
  view = {
    width = "20%",
    side = "right",
    signcolumn = "no",
  },

  renderer = {
    highlight_git = "name",
    highlight_opened_files = "name",
    icons = {
      glyphs = {
        git = {
          unstaged = "!",
          renamed = "»",
          untracked = "?",
          deleted = "✘",
          staged = "✓",
          unmerged = "",
          ignored = "◌",
        },
      },
    },
  },

  filters = {
    git_ignored = false,
  },

  actions = {
    open_file = {
      window_picker = {
        enable = false,
      },
    },
    expand_all = {
      max_folder_discovery = 100,
      exclude = { ".git", "target", "build" },
    },
  },

  on_attach = "default",
})

require("nvim-tree").setup({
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

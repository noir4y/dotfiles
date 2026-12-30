return {
  -- colorscheme
  {
    "rebelot/kanagawa.nvim",
    event = { "BufRead", "BufNewFile" },
    config = function()
      require("settings.colorscheme")
    end,
  },

  -- Dashboard
  {
    "nvimdev/dashboard-nvim",
    event = "VimEnter",
    config = function()
      require("settings.dashboard")
    end,
    dependencies = { { "nvim-tree/nvim-web-devicons" } },
  },

  -- Syntax Highlighting
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      require("settings.treesitter")
    end,
  },
  {
    "windwp/nvim-ts-autotag",
    lazy = false,
    opts = {},
  },

  -- Indent Line
  {
    "lukas-reineke/indent-blankline.nvim",
    event = { "BufRead", "BufNewFile" },
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      require("settings.ibl")
    end,
  },

  -- Airline
  {
    "nvim-lualine/lualine.nvim",
    event = { "BufRead", "BufNewFile" },
    config = function()
      require("settings.lualine")
    end,
  },

  -- Filetree
  {
    "nvim-tree/nvim-tree.lua",
    cmd = "NvimTreeToggle",
    init = function()
      vim.api.nvim_create_autocmd("VimEnter", {
        once = true,
        nested = true,
        callback = function(event)
          if vim.fn.exists("#nvim.dir#BufEnter") == 0 and vim.fn.isdirectory(event.file) == 1 then
            vim.cmd.NvimTreeToggle()
          end
        end,
      })
    end,
    config = function()
      require("settings.filetree")
    end,
  },

  -- fzf
  {
    "ibhagwan/fzf-lua",
    event = { "BufRead", "BufNewFile" },
    init = function()
      -- The dashboard can open a picker before Kanagawa loads.
      vim.api.nvim_set_hl(0, "FzfLuaNormal", { default = true, bg = "#383850" })
      vim.api.nvim_set_hl(0, "FzfLuaBorder", { default = true, link = "FzfLuaNormal" })
    end,
  },

  -- Window Resize
  {
    "simeji/winresizer",
    cmd = "WinResizerStartResize",
  },

  -- Git
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufRead", "BufNewFile" },
    config = function()
      require("settings.gitsigns")
    end,
  },

  -- Surround
  {
    "kylechui/nvim-surround",
    version = "*",
    event = { "BufRead", "BufNewFile" },
    config = function()
      require("nvim-surround").setup({})
    end,
  },

  -- Translate
  {
    "noir4y/comment-translate.nvim",
    event = { "BufRead", "BufNewFile" },
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
    },
    config = function()
      require("settings.translate")
    end,
  },

  -- LSP
  {
    "williamboman/mason.nvim",
    version = "^2.0.0",
    lazy = false,
    opts = {
      -- The dotfiles' zshrc may already have prepended Mason.
      PATH = vim.startswith(vim.env.PATH, vim.fn.stdpath("data") .. "/mason/bin:") and "skip" or "prepend",
      ui = {
        check_outdated_packages_on_open = false,
        border = "single",
      },
    },
  },

  {
    "williamboman/mason-lspconfig.nvim",
    version = "^2.0.0",
    event = { "VimEnter" },
    dependencies = {
      "williamboman/mason.nvim",
      "neovim/nvim-lspconfig",
      "hrsh7th/cmp-nvim-lsp",
    },
    config = function()
      require("settings.mason-lspconfig")
    end,
  },

  {
    "hrsh7th/nvim-cmp",
    event = { "InsertEnter", "CmdlineEnter" },
    dependencies = {
      "hrsh7th/cmp-nvim-lsp",
      "hrsh7th/cmp-buffer",
      "hrsh7th/cmp-path",
      "hrsh7th/cmp-calc",
      "hrsh7th/cmp-cmdline",
    },
    config = function()
      require("settings.nvim-cmp")
    end,
  },

  {
    "jay-babu/mason-null-ls.nvim",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "williamboman/mason.nvim",
      { "nvimtools/none-ls.nvim", dependencies = { "nvim-lua/plenary.nvim" } },
    },
    config = function()
      require("settings.null-ls")
    end,
  },

  -- DAP
  {
    "mfussenegger/nvim-dap",
    keys = { "<F1>", "<F2>", "<F3>", "<F4>", "<F5>", "<F9>", "<F10>" },
    dependencies = {
      { "theHamsta/nvim-dap-virtual-text", opts = {} },
      {
        "rcarriga/nvim-dap-ui",
        dependencies = { "nvim-neotest/nvim-nio" },
        config = function()
          require("dap.nvim-dap-ui")
        end,
      },
    },
    config = function()
      require("dap.nvim-dap")
    end,
  },

  -- Coding Agent
  {
    "zbirenbaum/copilot.lua",
    cmd = "Copilot",
    opts = {
      suggestion = { enabled = true },
      panel = { enabled = false },
      should_attach = function(bufnr)
        return vim.bo[bufnr].buflisted and vim.bo[bufnr].buftype == "" and not require("sensitive").protected(bufnr)
      end,
    },
  },
}

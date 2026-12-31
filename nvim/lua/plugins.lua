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
      local new_split
      local function enter_directory(event, keep_cwd)
        local win = vim.api.nvim_get_current_win()
        if event.event == "DirChanged" then
          if not vim.v.event.changed_window then
            vim.w.temporary_cwd = nil
            vim.w.pending_lcd = nil
          end
          return
        elseif event.event == "WinLeave" then
          new_split = nil
        elseif event.event == "WinNew" then
          new_split = win
          local tab, nr = unpack(vim.fn.win_id2tabwin(require("privacy-state").focused_win))
          if nr > 0 and vim.fn.haslocaldir(nr, tab) == 1 and vim.fn.haslocaldir() == 0 then
            -- Otherwise win_execute() restores the foreground window's local cwd as the global cwd.
            vim.cmd("noautocmd lcd .")
            vim.w.temporary_cwd = true
          end
        elseif event.event == "WinEnter" and new_split ~= win and vim.w.temporary_cwd then
          vim.w.temporary_cwd = nil
          vim.cmd.cd({
            args = { vim.fn.getcwd(-1, -1) },
            magic = { file = false, bar = false },
            mods = { noautocmd = true },
          })
        end

        local path = vim.api.nvim_buf_get_name(event.buf)
        local buf = vim.bo[event.buf]
        if buf.buftype ~= "" or vim.fn.isdirectory(path) == 0 then
          if event.event == "BufEnter" then
            new_split = nil
          end
          vim.w.directory_buf = nil
          return
        end
        if event.event == "WinNew" or event.event == "WinLeave" then
          vim.w.directory_buf = event.buf
          return
        end
        local multiple = #vim.api.nvim_list_wins() > 1
        if new_split == win and event.event == "BufEnter" then
          new_split = nil
          vim.w.pending_lcd = true
          -- win_execute() can restore the original window without another WinEnter.
          vim.schedule(function()
            if win == vim.api.nvim_get_current_win() and event.buf == vim.api.nvim_get_current_buf() then
              local pending = vim.w.pending_lcd
              vim.w.pending_lcd = nil
              enter_directory(event, not pending)
            end
          end)
          return
        end
        if multiple and not require("autocmds").is_focused_window() then
          return
        end

        local rendered = buf.filetype == "netrw" and vim.api.nvim_buf_line_count(event.buf) > 1
        if vim.w.directory_buf == event.buf and (event.event == "WinEnter" or rendered) then
          return
        end
        if not keep_cwd then
          vim.cmd.lcd({ args = { path }, magic = { file = false, bar = false } })
        end
        vim.w.directory_buf = event.buf
        if rendered then
          return
        end
        if multiple then
          -- nvim-tree shares one root across tabs and supports one tree window per tab.
          vim.g.netrw_dirhistmax = 0
          -- The narrow listing tries to unmap missing buffer-local w and b (E31).
          vim.g.netrw_liststyle = 2
          vim.cmd("packadd! netrw")
          buf.modifiable = true
          vim.fn["netrw#LocalBrowseCheck"](path)
        else
          buf.buflisted = false
          local tree = require("nvim-tree.api").tree
          if tree.is_visible() then
            -- Closing the last window makes nvim-tree open a listed buffer, possibly another directory.
            vim.cmd.split()
            tree.close()
          end
          tree.open({ current_window = true })
        end
      end

      vim.api.nvim_create_autocmd("VimEnter", {
        once = true,
        nested = true,
        callback = function(event)
          if vim.fn.exists("#nvim.dir#BufEnter") == 1 then
            return
          end
          vim.api.nvim_create_autocmd({ "BufEnter", "WinNew", "WinEnter", "WinLeave", "DirChanged" }, {
            group = vim.api.nvim_create_augroup("FileTreeDirectory", { clear = true }),
            nested = true,
            callback = enter_directory,
          })
          local first = vim.api.nvim_get_current_win()
          enter_directory(event)
          for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            local buf = vim.api.nvim_win_get_buf(win)
            if win ~= first and vim.fn.isdirectory(vim.api.nvim_buf_get_name(buf)) == 1 then
              vim.api.nvim_set_current_win(win)
            end
          end
          if vim.api.nvim_get_current_win() ~= first then
            vim.api.nvim_set_current_win(first)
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

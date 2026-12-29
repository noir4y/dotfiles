require("gitsigns").setup({
  signs = {
    add = { text = "│" },
    change = { text = "│" },
    delete = { text = "_" },
    topdelete = { text = "‾" },
  },
  attach_to_untracked = true,
  current_line_blame_formatter = "<author>, <author_time:%Y-%m-%d> - <summary>",
  preview_config = { border = "single" },
  on_attach = function(bufnr)
    local gs = package.loaded.gitsigns

    local function map(mode, l, r)
      vim.keymap.set(mode, l, r, { buffer = bufnr })
    end

    -- Navigation
    map("n", "<leader>]", function()
      if vim.wo.diff then
        vim.cmd.normal({ vim.v.count1 .. "]c", bang = true })
      else
        gs.nav_hunk("next")
      end
    end)

    map("n", "<leader>[", function()
      if vim.wo.diff then
        vim.cmd.normal({ vim.v.count1 .. "[c", bang = true })
      else
        gs.nav_hunk("prev")
      end
    end)

    -- Actions
    map("n", "<leader>Hs", gs.stage_hunk)
    map("n", "<leader>Hr", gs.reset_hunk)
    map("v", "<leader>Hs", function()
      gs.stage_hunk({ vim.fn.line("."), vim.fn.line("v") })
    end)
    map("v", "<leader>Hr", function()
      gs.reset_hunk({ vim.fn.line("."), vim.fn.line("v") })
    end)
    map("n", "<leader>HS", gs.stage_buffer)
    map("n", "<leader>Hu", gs.undo_stage_hunk)
    map("n", "<leader>HR", gs.reset_buffer)
    map("n", "<leader>Hp", gs.preview_hunk)
    map("n", "<leader>Hb", function()
      gs.blame_line({ full = true })
    end)
    map("n", "<leader>tl", gs.toggle_current_line_blame)
    map("n", "<leader>Hd", gs.diffthis)
    map("n", "<leader>HD", function()
      gs.diffthis("~")
    end)
    map("n", "<leader>td", gs.toggle_deleted)

    -- Text object
    map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>")
  end,
})

local handle_directories = vim.fn.exists("#nvim.dir#BufEnter") == 0

if handle_directories then
  -- The first toggle can load this plugin after the directory's BufEnter.
  -- Its first explorer is initialized from the current window's cwd.
  local initial = vim.api.nvim_buf_get_name(0)
  if vim.fn.isdirectory(initial) == 1 then
    vim.cmd.lcd({ args = { initial }, magic = { file = false, bar = false } })
  end

  -- Opening a directory in place can reuse the last explorer root.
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

-- On 0.12, win_execute() can leave a window's local cwd as the global cwd.
local sync_cwd = vim.fn.has("nvim-0.13") == 1

require("nvim-tree").setup({
  -- lazy.nvim disables netrwPlugin. Keep directory handling without clearing
  -- its FileExplorer group, which does not exist on Neovim 0.12.
  disable_netrw = true,
  hijack_netrw = false,
  -- The built-in browser owns read-only directory buffers, even those opened
  -- before nvim-tree loaded. Keep :NvimTreeToggle independent of that listing.
  hijack_directories = { enable = handle_directories },
  respect_buf_cwd = sync_cwd,
  sort = { sorter = "extension" },
  update_focused_file = {
    enable = true,
    update_root = { enable = sync_cwd },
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
    change_dir = { enable = sync_cwd },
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

if not sync_cwd then
  local api = require("nvim-tree.api")
  -- The public get_nodes() copies every node, even for a root lookup.
  local explorer = require("nvim-tree.core").get_explorer

  vim.api.nvim_create_user_command("NvimTreeFindFile", function()
    api.tree.find_file({ open = true, focus = true, update_root = true })
  end, { bang = true, bar = true, desc = "nvim-tree: find file" })

  local function follow_file(path, cwd)
    local root = explorer().absolute_path
    local outside = path == "" or not vim.fs.relpath(root, path)
    if vim.fn.filereadable(path) == 1 then
      if outside then
        api.tree.find_file({ buf = path, update_root = true })
      end
    elseif cwd and vim.fn.isdirectory(path) == 0 then
      if outside or (vim.fs.relpath(root, cwd) and vim.fs.relpath(cwd, path)) then
        api.tree.change_root(cwd)
      end
    end
  end

  -- An explicit path creates a new explorer before TreePreOpen.
  local rendered, source, pending
  api.events.subscribe(api.events.Event.TreePreOpen, function()
    if rendered and rendered == explorer() then
      source = { path = vim.api.nvim_buf_get_name(0), cwd = vim.fn.getcwd() }
    end
  end)
  -- In-place opens draw the original explorer once more after TreeOpen.
  api.events.subscribe(api.events.Event.TreeOpen, function()
    pending, source = source, nil
  end)
  api.events.subscribe(api.events.Event.TreeRendered, function()
    rendered = explorer()
    if pending then
      local file = pending
      pending = nil
      follow_file(file.path, file.cwd)
    end
  end)

  -- A temporary win_execute() can return without another BufEnter.
  local last_buf
  vim.api.nvim_create_autocmd("SafeState", {
    group = vim.api.nvim_create_augroup("FileTreeFocus", { clear = true }),
    callback = function(event)
      if last_buf ~= event.buf and api.tree.is_visible() then
        follow_file(vim.api.nvim_buf_get_name(event.buf))
      end
      last_buf = event.buf
    end,
  })
end

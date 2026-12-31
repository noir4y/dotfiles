-- On 0.12, win_execute() can leave a window's local cwd as the global cwd.
local sync_cwd = vim.fn.has("nvim-0.13") == 1

require("nvim-tree").setup({
  disable_netrw = false,
  hijack_netrw = false,
  hijack_directories = { enable = false },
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

  local function current_path()
    return vim.bo.filetype == "netrw" and vim.b.netrw_curdir or vim.api.nvim_buf_get_name(0)
  end

  local function discard_empty(event)
    local buf = vim.fn.getbufinfo(event.buf)[1]
    if buf and buf.hidden == 1 and buf.name == "" and buf.changed == 0 then
      if buf.linecount == 1 and vim.fn.getbufline(event.buf, 1)[1] == "" then
        vim.api.nvim_buf_delete(event.buf, {})
      end
    end
  end

  local function keep_cwd(command)
    return function(opts)
      local last = #vim.api.nvim_list_wins() == 1
      command(opts)
      -- The last tree opens a listed buffer in a split. Leave a directory argument
      -- for :next before the split's scheduled handler changes cwd and reopens it.
      if not last or vim.fn.isdirectory(vim.api.nvim_buf_get_name(0)) == 0 then
        return
      end
      vim.cmd.enew()
      -- A hidden placeholder would take precedence over regular files on the next close.
      vim.api.nvim_create_autocmd("BufHidden", {
        buffer = 0,
        once = true,
        callback = vim.schedule_wrap(discard_empty),
      })
    end
  end

  local closes_tree = { NvimTreeClose = true, NvimTreeToggle = true, NvimTreeFindFileToggle = true }
  api.events.subscribe(api.events.Event.TreeAttachedPost, function(buf)
    local opts = { buf = buf, silent = true, nowait = true, desc = "nvim-tree: Close" }
    vim.keymap.set("n", "q", "<Cmd>NvimTreeClose<CR>", opts)
    -- A copied tree buffer after :tab split still needs the original toggle to open a tree.
    for _, cmd in ipairs(api.commands.get()) do
      if closes_tree[cmd.name] then
        vim.api.nvim_buf_create_user_command(buf, cmd.name, keep_cwd(cmd.command), cmd.opts)
      end
    end
  end)

  vim.api.nvim_create_user_command("NvimTreeToggle", function(opts)
    local path = current_path()
    local initial = vim.v.vim_did_enter == 0 and vim.fn.isdirectory(path) == 1
    if initial then
      vim.bo.buflisted = false
      vim.cmd.lcd({ args = { path }, magic = { file = false, bar = false } })
    end
    local first_listing = opts.args == "" and vim.bo.filetype == "netrw" and not explorer()
    api.tree.toggle({ path = first_listing and path or opts.args, current_window = initial })
  end, { nargs = "?", complete = "dir", desc = "nvim-tree: toggle" })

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
    elseif cwd and vim.fn.isdirectory(path) == 1 then
      api.tree.change_root(path)
    elseif cwd then
      if outside or (vim.fs.relpath(root, cwd) and vim.fs.relpath(cwd, path)) then
        api.tree.change_root(cwd)
      end
    end
  end

  -- An explicit path creates a new explorer before TreePreOpen.
  local rendered, source, pending
  api.events.subscribe(api.events.Event.TreePreOpen, function()
    if rendered and rendered == explorer() then
      source = { path = current_path(), cwd = vim.fn.getcwd() }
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

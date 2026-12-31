local api = vim.api

local function settle()
  local settled = false
  vim.schedule(function()
    settled = true
  end)
  assert(vim.wait(1000, function()
    return settled
  end))
end

local function check_switch(global_cwd, native)
  local split = vim.list_contains(vim.v.argv, "-O")
  local tabs = vim.list_contains(vim.v.argv, "-p")
  local file_first = vim.list_contains(vim.v.argv, "old.txt")
  local first = api.nvim_get_current_win()
  local function check_layout()
    assert(vim.fn.winnr("$") == (split and 2 or 1), "Wrong number of windows")
    assert(vim.fn.tabpagenr("$") == (tabs and 2 or 1), "Wrong number of tabs")
    assert(vim.fn.getcwd(-1, -1) == global_cwd, "Directory switch changed the global cwd")
  end
  local function check_listing(dir)
    check_layout()
    local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert(listing:find("only-" .. dir .. ".txt", 1, true), "Missing listing for " .. dir)
    assert(vim.fn.getcwd() == vim.fs.joinpath(global_cwd, dir), "Wrong window cwd for " .. dir)
    if native then
      assert(vim.bo.filetype == "directory" and vim.bo.readonly and not package.loaded["nvim-tree"])
    end
  end
  local function check_first()
    if file_first then
      check_layout()
      assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(global_cwd, "old.txt"))
      assert(api.nvim_get_current_line() == "old content" and vim.fn.getcwd() == global_cwd)
    else
      check_listing("one")
    end
  end

  local function check_toggle(root, ...)
    vim.cmd.NvimTreeToggle(...)
    local tree = require("nvim-tree.api").tree
    assert(tree.get_nodes().absolute_path == root, "Toggle missed " .. root)
    vim.cmd.NvimTreeToggle()
    check_layout()
  end

  local function check_local_edit(dir)
    assert(vim.fn.haslocaldir() == 1, "Split lost an explicit :lcd")
    vim.cmd.edit(dir == "." and "old.txt" or "demo.txt")
    assert(api.nvim_get_current_line() == (dir == "." and "old content" or "two content"), "Split reset :lcd")
    vim.cmd.close()
  end

  check_first()
  local keys = vim.g.close_tree_keys
  if keys then
    local tree = require("nvim-tree.api").tree
    if keys == "q" then
      vim.cmd.lcd("../three")
    end
    local cwd = vim.fn.getcwd()
    local function close_tree()
      assert(tree.is_visible())
      api.nvim_feedkeys(vim.keycode(keys), "xt", false)
      -- Allow the directory handler for nvim-tree's replacement split to run.
      settle()
      check_layout()
      assert(vim.fn.getcwd() == cwd, keys .. " changed the working directory")
      assert(not tree.is_visible(), keys .. " reopened the tree")
      assert(vim.fn.argidx() == 0)
    end
    close_tree()
    if keys == ":NvimTreeToggle<CR>" then
      local function check_tree(dir)
        settle()
        local buf = api.nvim_win_get_buf(tree.winid())
        local entries = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
        assert(entries:find("only-" .. dir .. ".txt", 1, true), "Stale directory listing for " .. dir)
      end
      vim.cmd("edit ../three | vnew")
      check_tree("three")
      vim.cmd.close()
      check_listing("three")
      vim.cmd.NvimTreeClose()
      -- The target is below the last line of the previous listing.
      vim.cmd("edit ../two/z-last.txt | NvimTreeFindFile")
      check_tree("two")
      api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
      assert(api.nvim_get_current_line() == "last file", "NvimTreeFindFile lost its selection")
      assert(vim.v.errmsg == "", vim.v.errmsg)
      return
    elseif keys == ":NvimTreeFindFileToggle!<CR>" then
      api.nvim_feedkeys(vim.keycode("idraft<Esc>u"), "xt", false)
      assert(not vim.bo.modified and api.nvim_get_current_line() == "")
      vim.cmd.next()
      settle()
      check_listing("two")
      api.nvim_feedkeys(vim.keycode("q<C-r>"), "xt", false)
      assert(api.nvim_get_current_line() == "draft", "Lost the redo history")
      assert(vim.v.errmsg == "", vim.v.errmsg)
      return
    elseif keys == ":NvimTreeClose<CR>" then
      vim.cmd.badd("../two/demo.txt")
      vim.cmd("next | NvimTreeClose")
      settle()
      check_layout()
      assert(api.nvim_get_current_line() == "two content", "Chained close missed the file")
      assert(vim.v.errmsg == "", vim.v.errmsg)
      return
    elseif keys == "q" then
      vim.cmd.next()
      check_listing("two")
      vim.cmd.edit("demo.txt")
      assert(vim.wait(1000, function()
        return #api.nvim_list_wins() == 2
      end))
      vim.cmd.NvimTreeClose()
      vim.cmd.edit(".")
      assert(tree.is_visible())
      api.nvim_feedkeys("q", "xt", false)
      settle()
      check_layout()
      assert(api.nvim_get_current_line() == "two content", "An empty buffer took precedence over the file")
      vim.cmd.previous()
      check_listing("one")
      assert(vim.v.errmsg == "", vim.v.errmsg)
      return
    end
    if keys == "<Space>n" then
      local draft = api.nvim_get_current_buf()
      api.nvim_set_current_line("unsaved draft")
      for _ = 1, 2 do
        vim.cmd.edit(".")
        close_tree()
        assert(api.nvim_get_current_line() == "", "Expected an empty buffer")
      end
      assert(api.nvim_buf_get_lines(draft, 0, 1, false)[1] == "unsaved draft", "Lost the draft")
    end
    vim.cmd.edit("demo.txt")
    assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(cwd, "demo.txt"))
    assert(api.nvim_get_current_line() == vim.fs.basename(cwd) .. " content")
    local other = vim.fn.bufnr(vim.fs.joinpath(global_cwd, "two"))
    for _, jump in ipairs(vim.fn.getjumplist()[1]) do
      assert(jump.bufnr ~= other, "Closing the tree added an unvisited directory to the jump list")
    end
    assert(vim.fn.bufnr("#") ~= other, "Closing the tree made an unvisited directory the alternate buffer")
    for _, buf in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
      assert(buf.name ~= "" or buf.changed == 1, "Closing the tree left an empty buffer in the list")
    end
    vim.cmd.next()
    check_listing("two")
    vim.cmd.previous()
    check_listing("one")
    assert(vim.v.errmsg == "", vim.v.errmsg)
    return
  end
  local target = (split or tabs) and vim.v.argv[#vim.v.argv] or "two"
  if split and not native then
    local other = api.nvim_win_get_buf(vim.fn.win_getid(2))
    local listing = table.concat(api.nvim_buf_get_lines(other, 0, -1, false), "\n")
    assert(listing:find("only-" .. target .. ".txt", 1, true), "Empty startup split")
    assert(vim.fn.getcwd(2) == vim.fs.joinpath(global_cwd, target), "Wrong startup split cwd")
  end
  if file_first and tabs then
    for _, win in ipairs({ first, vim.fn.win_getid(1, 2) }) do
      vim.fn.win_execute(win, "split two")
      vim.cmd.edit("old.txt")
      assert(api.nvim_get_current_line() == "old content", "Temporary split changed the relative path")
    end
    for _, dir in ipairs({ ".", "two" }) do
      vim.cmd("split one | lcd " .. dir)
      assert(vim.wait(1000, function()
        return vim.bo.filetype == "netrw"
      end))
      check_local_edit(dir)
    end
    return
  end
  if not native and tabs then
    vim.cmd("normal -")
    -- netrw leaves the buffer unnamed when another window already lists this directory.
    vim.cmd("0file")
    check_toggle(global_cwd)
    check_toggle(vim.fs.joinpath(global_cwd, "one"), ".")
    check_toggle(global_cwd)
    vim.cmd.edit(".")
    check_toggle(vim.fs.joinpath(global_cwd, "one"))
    check_listing("one")
  end
  if split then
    vim.cmd.wincmd("w")
  elseif tabs then
    vim.cmd("normal! gt")
  elseif vim.fn.argc() > 1 then
    vim.cmd.next()
    if vim.fn.argc() == 3 then
      check_listing("two")
      vim.cmd.next()
      check_listing("three")
      vim.cmd.previous()
    end
  else
    vim.cmd.edit("../two")
  end
  check_listing(target)
  if not native and tabs then
    check_toggle(vim.fs.joinpath(global_cwd, target))
    check_listing(target)
  elseif not native and file_first then
    vim.fn.win_execute(first, "aboveleft split old.txt")
    assert(vim.fn.getcwd(-1, -1) == global_cwd, "Background file split changed the global cwd")
    local listing = api.nvim_get_current_win()
    vim.cmd.cd("../two")
    api.nvim_set_current_win(vim.fn.win_getid(1))
    assert(vim.fn.haslocaldir() == 0 and vim.fn.getcwd() == vim.fs.joinpath(global_cwd, "two"), "Split ignored :cd")
    vim.cmd.cd(global_cwd)
    vim.cmd.close()
    api.nvim_set_current_win(listing)
    vim.cmd.lcd(target)
    for _, dir in ipairs({ ".", "two" }) do
      vim.fn.win_execute(first, "aboveleft split old.txt | lcd " .. dir)
      api.nvim_set_current_win(vim.fn.win_getid(1))
      check_local_edit(dir)
      api.nvim_set_current_win(listing)
    end
    check_listing(target)
  end
  vim.cmd.edit("demo.txt")
  settle()
  assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(global_cwd, target, "demo.txt"), "Wrong relative edit")
  assert(api.nvim_get_current_line() == target .. " content", "Wrong file contents")
  assert(vim.fn.getcwd(-1, -1) == global_cwd, "Relative edit changed the global cwd")
  if split or tabs then
    local second = api.nvim_get_current_win()
    assert(second ~= first, "Lost the second window")
    api.nvim_set_current_win(first)
    check_first()
    if not native and file_first then
      vim.cmd.vsplit()
      local foreground = api.nvim_get_current_win()
      vim.fn.win_execute(first, "split two")
      vim.cmd.edit("old.txt")
      assert(api.nvim_get_current_line() == "old content", "Background split redirected a relative edit")
      local background = vim.fn.bufwinid(vim.fs.joinpath(global_cwd, "two"))
      api.nvim_set_current_win(background)
      assert(vim.fn.getcwd() == vim.fs.joinpath(global_cwd, "two"), "Missing split cwd on focus")
      vim.cmd.close()
      api.nvim_set_current_win(foreground)
      vim.fn.win_execute(first, "edit two")
      assert(vim.fn.getcwd() == global_cwd, "Background directory changed the foreground cwd")
      api.nvim_set_current_win(first)
      assert(vim.fn.getcwd() == vim.fs.joinpath(global_cwd, "two"), "Missing directory cwd on focus")
    elseif not file_first then
      if not native then
        vim.cmd.lcd("../two")
        api.nvim_set_current_win(second)
        api.nvim_set_current_win(first)
        assert(vim.fn.getcwd() == vim.fs.joinpath(global_cwd, "two"), "Returning to the listing reset :lcd")
        vim.cmd.vsplit("demo.txt")
        assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(global_cwd, "two", "demo.txt"), "New split reset :lcd")
        assert(api.nvim_get_current_line() == "two content")
        vim.cmd.close()
      end
      api.nvim_set_current_win(second)
      vim.cmd.previous()
      check_listing("one")
      vim.cmd.edit(".")
      check_listing("one")
      if not native then
        vim.cmd("normal -")
        vim.cmd.lcd("../two")
        api.nvim_set_current_win(first)
        api.nvim_set_current_win(second)
        vim.cmd.edit("demo.txt")
        assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(global_cwd, "two", "demo.txt"), "Navigation reset :lcd")
        assert(api.nvim_get_current_line() == "two content")
      end
    end
  end
  assert(vim.v.errmsg == "", vim.v.errmsg)
end

local function run()
  assert(#api.nvim_list_uis() == 0)
  local global_cwd = assert(vim.uv.fs_realpath(vim.env.XDG_CONFIG_HOME))
  local native = vim.fn.exists("#nvim.dir#BufEnter") == 1
  if vim.list_contains(vim.v.argv, "one") then
    return check_switch(global_cwd, native)
  end
  assert(vim.fn.argc() == 1)
  local directory = vim.fs.joinpath(global_cwd, "nvim", "tests")
  local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(listing:find("verify.lua", 1, true), "Missing verify.lua before the first toggle")
  assert(vim.fn.getcwd() == directory, "Wrong startup window cwd")
  assert(vim.fn.getcwd(-1, -1) == global_cwd, "Directory startup changed the global cwd")
  if native then
    assert(vim.bo.filetype == "directory" and vim.bo.readonly and not package.loaded["nvim-tree"])
  else
    assert(vim.bo.filetype == "NvimTree")
    assert(vim.fn.winnr("$") == 1, "Unexpected startup split")
    if vim.list_contains(vim.v.argv, "+NvimTreeToggle") then
      vim.cmd.lcd("../lua")
      vim.cmd.NvimTreeToggle()
      vim.cmd.edit("plugins.lua")
      assert(api.nvim_buf_get_name(0) == vim.fs.joinpath(global_cwd, "nvim/lua/plugins.lua"), "Toggle reset :lcd")
      return
    else
      local tree = require("nvim-tree.api")
      tree.marks.toggle(tree.tree.get_nodes().nodes[1])
      vim.cmd.edit(".")
      assert(#tree.marks.list() == 1, "Reloading the directory dropped the bookmark")
      tree.marks.clear()
    end
  end
  vim.cmd.edit("verify.lua")
  if not native then
    assert(vim.wait(1000, function()
      return #api.nvim_list_wins() == 2
    end), "The tree did not reopen beside the file")
  end
  local file = vim.fs.joinpath(directory, "verify.lua")
  assert(api.nvim_buf_get_name(0) == file, "Relative edit opened the wrong file")
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), vim.fn.readfile(file)))

  local original
  if native then
    vim.cmd.edit(directory)
    original = api.nvim_get_current_buf()
    vim.cmd.NvimTreeToggle()
  end
  local tree = require("nvim-tree.api").tree
  assert(tree.is_visible() and tree.get_nodes().absolute_path == directory, "Wrong initial tree root")
  local tree_buf = api.nvim_win_get_buf(tree.winid())
  local lines = table.concat(api.nvim_buf_get_lines(tree_buf, 0, -1, false), "\n")
  assert(lines:find("verify.lua", 1, true), "Missing file in the initial tree")
  vim.cmd.NvimTreeToggle()
  assert(not tree.is_visible())
  assert(vim.fn.getcwd(-1, -1) == global_cwd, "Opening a directory changed the global cwd")
  if native then
    assert(api.nvim_get_current_buf() == original and vim.bo.filetype == "directory" and vim.bo.readonly)
  end
  local parent = vim.fs.dirname(directory)
  vim.cmd.cd(parent)
  vim.cmd.edit("new.txt")
  vim.cmd.NvimTreeOpen()
  assert(tree.get_nodes().absolute_path == parent, "NvimTreeOpen ignored :cd for a new file")
  local marks = require("nvim-tree.api").marks
  marks.toggle(tree.get_nodes().nodes[1])
  assert(#marks.list() == 1)
  vim.cmd.NvimTreeClose()
  vim.cmd.NvimTreeToggle()
  assert(#marks.list() == 1, "Reopening the same directory discarded the bookmark")
  vim.cmd.NvimTreeToggle()
  vim.cmd.lcd(directory)
  vim.cmd.edit("other-new.txt")
  vim.cmd.NvimTreeToggle()
  assert(tree.get_nodes().absolute_path == directory, "The tree ignored :lcd for a new file")
  vim.cmd.NvimTreeToggle()
  if not native then
    vim.cmd.cd(parent)
    vim.cmd.edit("tests/directory.lua")
    local background = api.nvim_get_current_win()
    vim.cmd.vsplit()
    vim.cmd.NvimTreeToggle()
    tree.change_root(directory)
    marks.toggle(tree.get_nodes().nodes[1])
    tree.close()
    vim.fn.win_execute(background, "split lua/plugins.lua | call wait(20, {-> 0})")
    api.nvim_win_close(vim.fn.bufwinid("lua/plugins.lua"), false)
    vim.cmd.NvimTreeToggle()
    assert(tree.get_nodes().absolute_path == directory and #marks.list() == 1, "Lost the bookmarked subtree")
    tree.close()
    vim.cmd.cd(vim.fs.dirname(parent))
    vim.cmd.NvimTreeToggle()
    assert(#marks.list() == 1, "Changing to an ancestor discarded the bookmark")
    tree.close()
    vim.cmd.lcd(vim.fs.joinpath(parent, "lua"))
    vim.cmd.NvimTreeToggle()
    assert(#marks.list() == 1, "Changing to a sibling discarded the bookmark")
    tree.close()
    vim.cmd.cd(parent)
    vim.cmd.edit("tests/new.txt")
    vim.cmd.NvimTreeToggle()
    assert(tree.get_nodes().absolute_path == directory and #marks.list() == 1, "New file lost the bookmarked subtree")
    vim.cmd.wincmd("p")
    vim.cmd.edit("lua/plugins.lua")
    vim.cmd("doautocmd SafeState")
    assert(tree.get_nodes().absolute_path == parent, "The visible tree did not follow the foreground file")
    tree.change_root(vim.fs.joinpath(parent, "lua", "settings"))
    tree.close()
  end
  vim.cmd.cd(directory)
  vim.cmd.edit("../lua/plugins.lua")
  if not native then
    vim.cmd.NvimTreeToggle()
    assert(tree.get_nodes().absolute_path == vim.fs.joinpath(parent, "lua"), "Implicit toggle ignored the file")
    tree.close()
  end
  vim.cmd.NvimTreeToggle(".")
  assert(tree.get_nodes().absolute_path == directory, "The current file overrode an explicit tree root")
  if not native then
    vim.cmd.wincmd("p")
    vim.cmd.edit("directory.lua")
    assert(tree.is_visible())
    vim.cmd("edit ../lua/plugins.lua | NvimTreeFindFile")
    assert(tree.get_nodes().absolute_path == vim.fs.joinpath(parent, "lua"), "Explicit lookup missed the file")
    tree.change_root(directory)
  end
  vim.cmd.tabnew()
  vim.cmd.lcd("../lua")
  vim.cmd.edit("unsaved.txt")
  vim.cmd.NvimTreeToggle()
  assert(tree.get_nodes().absolute_path == vim.fs.joinpath(parent, "lua"), "A new tab reused the previous tab's root")
  if not native then
    tree.close()
    vim.cmd.lcd(directory)
    vim.cmd.edit("missing.txt")
    tree.open({ current_window = true })
    assert(tree.get_nodes().absolute_path == directory, "Wrong in-place root")
    local lines = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert(lines:find("verify.lua", 1, true), "Stale in-place listing")
    vim.cmd("tab split")
    vim.cmd.NvimTreeToggle("../lua")
    assert(tree.is_visible(), "Toggle failed after :tab split")
    assert(tree.get_nodes().absolute_path == vim.fs.joinpath(parent, "lua"), "Toggle ignored the requested root")
  end
  assert(vim.v.errmsg == "", vim.v.errmsg)
end

api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = vim.schedule_wrap(function()
    local ok, err = xpcall(run, debug.traceback)
    if not ok then
      print(err)
      vim.cmd("cquit!")
    end
    print("Neovim directory tests passed")
    vim.cmd("qa!")
  end),
})

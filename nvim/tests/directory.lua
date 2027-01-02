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
      assert(vim.bo.filetype == "directory" and vim.bo.readonly)
    else
      assert(vim.bo.filetype == "netrw")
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

  local function check_local_edit(dir)
    assert(vim.fn.haslocaldir() == 1, "Split lost an explicit :lcd")
    vim.cmd.edit(dir == "." and "old.txt" or "demo.txt")
    assert(api.nvim_get_current_line() == (dir == "." and "old content" or "two content"), "Split reset :lcd")
    vim.cmd.close()
  end

  check_first()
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
    assert(vim.fn.getcwd() == vim.fs.joinpath(global_cwd, "one"), "Navigation reset the window cwd")
    vim.cmd.edit(".")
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
  if not native and file_first then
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
  local function check_directory()
    local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert(listing:find("verify.lua", 1, true), "Missing verify.lua in the directory listing")
    assert(vim.fn.getcwd() == directory, "Wrong window cwd")
    assert(vim.fn.getcwd(-1, -1) == global_cwd, "Directory changed the global cwd")
    assert(vim.fn.winnr("$") == 1, "Unexpected split")
    if native then
      assert(vim.bo.filetype == "directory" and vim.bo.readonly)
    else
      assert(vim.bo.filetype == "netrw")
    end
  end
  check_directory()
  vim.cmd.edit(".")
  check_directory()
  vim.cmd.edit("verify.lua")
  settle()
  local file = vim.fs.joinpath(directory, "verify.lua")
  assert(api.nvim_buf_get_name(0) == file, "Relative edit opened the wrong file")
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), vim.fn.readfile(file)))
  assert(vim.fn.winnr("$") == 1, "Opening a file created a split")
  vim.cmd.edit(directory)
  check_directory()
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

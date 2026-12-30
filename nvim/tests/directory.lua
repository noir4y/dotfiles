local api = vim.api
local function run()
  assert(vim.fn.argc() == 1 and #api.nvim_list_uis() == 0)
  local global_cwd = assert(vim.uv.fs_realpath(vim.env.XDG_CONFIG_HOME))
  local directory = vim.fs.joinpath(global_cwd, "nvim", "tests")
  local native = vim.fn.exists("#nvim.dir#BufEnter") == 1
  local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(listing:find("verify.lua", 1, true), "Missing verify.lua before the first toggle")
  assert(vim.fn.getcwd() == directory, "Wrong startup window cwd")
  assert(vim.fn.getcwd(-1, -1) == global_cwd, "Directory startup changed the global cwd")
  if native then
    assert(vim.bo.filetype == "directory" and vim.bo.readonly and not package.loaded["nvim-tree"])
  else
    assert(vim.bo.filetype == "NvimTree")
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

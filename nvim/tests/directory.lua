-- Run with the exported tests directory as a startup argument. The tree
-- loads only after the directory has entered its window.
local api = vim.api
local function run()
  assert(vim.fn.argc() == 1 and #api.nvim_list_uis() == 0)
  local original = api.nvim_get_current_buf()
  local directory = assert(vim.uv.fs_realpath(api.nvim_buf_get_name(original)))
  local global_cwd = vim.fn.getcwd(-1, -1)
  local native = vim.fn.exists("#nvim.dir#BufEnter") == 1
  assert(vim.fn.filereadable(vim.fs.joinpath(directory, "verify.lua")) == 1)
  assert(not package.loaded["nvim-tree"])
  vim.cmd.NvimTreeToggle()
  local tree = require("nvim-tree.api").tree
  assert(tree.is_visible() and tree.get_nodes().absolute_path == directory, "Wrong initial tree root")
  local listing = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(listing:find("verify.lua", 1, true), "Missing file in the initial tree")
  vim.cmd.NvimTreeToggle()
  assert(not tree.is_visible())
  assert(vim.fn.getcwd(-1, -1) == global_cwd, "Opening a directory changed the global cwd")
  if native then
    assert(api.nvim_get_current_buf() == original and vim.bo.filetype == "directory" and vim.bo.readonly)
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

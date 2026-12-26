-- Run from nvim/ with nvim --headless -u NONE -i NONE -c 'luafile tests/privacy.lua'
local api, fn = vim.api, vim.fn
assert(vim.v.vim_did_enter == 0 and fn.argc() == 0 and #api.nvim_list_uis() == 0, "Use a fresh headless process")
vim.opt.runtimepath:prepend(fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h"))

local function run()
  local dir = fn.tempname()
  assert(fn.mkdir(dir, "p") == 1)
  vim.cmd.cd(dir)
  vim.o.directory, vim.o.undodir, vim.o.backupdir = dir, dir, dir
  -- Remove Neovim's default skip for temporary directories so the test can observe backups.
  vim.o.backupskip = ""
  require("options")
  require("autocmds")
  assert(vim.o.writebackup)
  vim.o.backup, vim.o.fileignorecase, vim.o.autoread = true, false, true

  fn.writefile({ "one", "two  " }, "normal.md")
  vim.cmd.edit("normal.md")
  api.nvim_buf_set_lines(0, 0, 1, false, { "changed" })
  assert(fn.filereadable(fn.swapname(0)) == 1)
  vim.cmd("silent write")
  assert(fn.readfile("normal.md")[2] == "two  ")
  assert(fn.filereadable("normal.md~") == 1 and fn.filereadable(fn.undofile("normal.md")) == 1)
  local normal = api.nvim_get_current_buf()

  fn.writefile({ "original" }, ".env")
  vim.cmd.split(".env")
  fn.writefile({ "reloaded in background" }, "normal.md")
  vim.cmd.checktime()
  assert(api.nvim_buf_get_lines(normal, 0, 1, false)[1] == "reloaded in background")
  assert(vim.o.clipboard == "", "Background reload restored clipboard sharing")
  api.nvim_buf_set_lines(0, 0, -1, false, { "replacement" })
  vim.cmd("silent saveas public.txt")
  assert(vim.o.clipboard == "unnamedplus" and require("sensitive").protected(0))
  assert(not vim.bo.swapfile and not vim.bo.undofile and fn.filereadable(fn.undofile("public.txt")) == 0)

  fn.writefile({ "example" }, "server.PEM")
  fn.writefile({ "example" }, ".env.local")
  assert(vim.uv.fs_symlink(".env.local", "alias.txt"))
  for _, path in ipairs({ "server.PEM", "alias.txt" }) do
    vim.cmd.edit(path)
    assert(not vim.bo.swapfile and not vim.bo.undofile and vim.o.clipboard == "")
    api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    vim.cmd("silent write")
    assert(fn.swapname(0) == "" and fn.filereadable(fn.undofile(path)) == 0)
    assert(fn.filereadable(path .. "~") == 0, "Unexpected backup for " .. path)
  end
  vim.cmd.edit("ordinary.txt")
  assert(vim.bo.swapfile and vim.bo.undofile and vim.o.clipboard == "unnamedplus")
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
  print(err)
  vim.cmd("cquit!")
end
print("Neovim privacy tests passed")
vim.cmd("qa!")

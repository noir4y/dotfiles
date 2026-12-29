-- Run from nvim/ with nvim --headless -u NONE -i NONE -c 'luafile tests/privacy.lua'
local api, fn = vim.api, vim.fn
assert(vim.v.vim_did_enter == 0 and fn.argc() == 0 and #api.nvim_list_uis() == 0, "Use a fresh headless process")
local config = fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(config)
local reload = "luafile " .. fn.fnameescape(vim.fs.joinpath(config, "lua/autocmds.lua"))

local copied
local function copy(lines)
  copied = lines[1]
end
local function paste()
  return { {}, "v" }
end
vim.g.clipboard = {
  name = "privacy test",
  copy = { ["+"] = copy, ["*"] = copy },
  paste = { ["+"] = paste, ["*"] = paste },
}

local function check_yank(share, command)
  copied = nil
  if command then
    vim.cmd(command)
  else
    api.nvim_feedkeys("yy", "xt", false)
  end
  local line = api.nvim_get_current_line()
  assert(fn.getreg("0", 1, true)[1] == line, "Yank failed")
  assert(copied == (share and line or nil), "Unexpected clipboard behavior for " .. fn.bufname())
end

local should_attach

local function swapname()
  -- Unlike nvim_buf_* APIs, swapname(0) can refer to the alternate file.
  return fn.swapname(api.nvim_get_current_buf())
end

local function check_protected()
  assert(not should_attach(0), "Copilot allowed for " .. fn.bufname())
  assert(not vim.bo.swapfile and not vim.bo.undofile)
  assert(swapname() == "" and fn.filereadable(fn.undofile(fn.bufname())) == 0)
end

local function check_saveas(path, target)
  fn.writefile({ "source" }, path)
  vim.cmd.edit(path)
  vim.o.clipboard = "unnamed"
  local source, swap = api.nvim_get_current_buf(), swapname()
  assert(should_attach(source) and fn.filereadable(swap) == 1)

  -- A client attached before the name changed must be detached, even without the plugin installed.
  local clients, detach = vim.lsp.get_clients, vim.lsp.buf_detach_client
  local detached = false
  vim.lsp.get_clients = function(filter)
    return filter.bufnr == source and filter.name == "copilot" and not detached and { { id = 7 } } or {}
  end
  vim.lsp.buf_detach_client = function(buf, id)
    assert(buf == source and id == 7)
    detached = true
  end
  vim.cmd("silent saveas " .. target)
  vim.lsp.get_clients, vim.lsp.buf_detach_client = clients, detach
  assert(detached and fn.filereadable(swap) == 0)
  check_protected()
  check_yank(false)

  -- The other half of :saveas only held a name. It must still support ordinary editing.
  vim.cmd.edit(path)
  assert(api.nvim_get_current_buf() ~= source and should_attach(0), "Source inherited sensitive history")
  assert(vim.o.clipboard == "unnamed" and vim.bo.swapfile and vim.bo.undofile)
  check_yank(true)
  api.nvim_set_current_line("changed")
  vim.cmd("silent write")
  assert(fn.filereadable(swapname()) == 1 and fn.filereadable(fn.undofile(path)) == 1)
  vim.o.clipboard = "unnamedplus"
end

local function run()
  should_attach = vim.iter(require("plugins")):find(function(spec)
    return spec[1] == "zbirenbaum/copilot.lua"
  end).opts.should_attach
  local dir = fn.tempname()
  assert(fn.mkdir(dir, "p") == 1)
  vim.cmd.cd(dir)
  vim.o.directory, vim.o.undodir, vim.o.backupdir = dir, dir, dir
  -- Remove Neovim's default skip for temporary directories so the test can observe backups.
  vim.o.backupskip = ""
  -- Like command-line files, these buffers predate the configuration's option defaults.
  fn.writefile({ "startup" }, ".env.startup")
  vim.cmd.badd(".env.startup")
  vim.cmd.badd(".env.argument")
  require("options")
  -- Observe swap before our BufReadPre callback has a chance to remove it.
  local initial_swap = {}
  api.nvim_create_autocmd("BufReadPre", {
    callback = function(event)
      initial_swap[event.buf] = fn.swapname(event.buf)
    end,
  })
  require("autocmds")
  assert(vim.o.writebackup)
  vim.o.backup, vim.o.fileignorecase, vim.o.autoread = true, false, true

  fn.writefile({ "one", "two  " }, "normal.md")
  vim.cmd.edit("normal.md")
  api.nvim_buf_set_lines(0, 0, 1, false, { "changed" })
  assert(fn.filereadable(swapname()) == 1)
  vim.cmd("silent write")
  assert(fn.readfile("normal.md")[2] == "two  ")
  assert(fn.filereadable("normal.md~") == 1 and fn.filereadable(fn.undofile("normal.md")) == 1)
  local normal = api.nvim_get_current_buf()
  check_yank(true)

  vim.cmd.enew()
  api.nvim_set_current_line("first write")
  vim.cmd("silent write .env")
  check_protected()
  check_yank(false, "yank")
  check_yank(false)
  -- Reopening an unlisted buffer emits BufAdd, with its local options reset.
  vim.cmd.bdelete()
  vim.cmd.edit(".env")
  assert(initial_swap[api.nvim_get_current_buf()] == "", "Reopened secret briefly created a swap")
  check_protected()
  -- bufload() can reuse the unlisted buffer without emitting BufAdd.
  local unlisted = api.nvim_get_current_buf()
  vim.cmd.bdelete()
  fn.bufload(unlisted)
  assert(initial_swap[unlisted] == "", "Loading an unlisted secret briefly created a swap")
  assert(not vim.bo[unlisted].swapfile and not vim.bo[unlisted].undofile and not should_attach(unlisted))
  -- With a hidden buffer and no event-loop turn, BufReadPre can be the first
  -- opportunity to remove Neovim's empty swap header, before it reads any text.
  vim.cmd.edit(".env")
  vim.cmd.edit("normal.md")
  vim.cmd("bdelete " .. unlisted)
  initial_swap[unlisted] = nil
  fn.bufload(unlisted)
  assert(initial_swap[unlisted] and fn.filereadable(initial_swap[unlisted]) == 0)
  assert(fn.swapname(unlisted) == "" and not vim.bo[unlisted].swapfile and not vim.bo[unlisted].undofile)
  check_yank(true)

  local ordinary_win = api.nvim_get_current_win()
  vim.cmd.split(".env.startup")
  local secret_win = api.nvim_get_current_win()
  local startup = api.nvim_get_current_buf()
  assert(initial_swap[startup] == "")
  check_protected()
  vim.cmd(reload)
  check_yank(false, "yank")
  fn.writefile({ "reloaded in background" }, "normal.md")
  vim.cmd.checktime()
  assert(api.nvim_buf_get_lines(normal, 0, 1, false)[1] == "reloaded in background")
  assert(vim.o.clipboard == "", "Background reload restored clipboard sharing")
  vim.cmd.wincmd("w")
  fn.writefile({ "background change" }, ".env.startup")
  vim.cmd.checktime()
  assert(api.nvim_buf_get_lines(startup, 0, 1, false)[1] == "background change")
  check_yank(true)
  vim.cmd.wincmd("w")
  api.nvim_buf_set_name(normal, "background.md")
  check_yank(false)
  -- A non-focused split can emit BufEnter without ever owning the clipboard.
  api.nvim_win_set_buf(ordinary_win, fn.bufadd("other.txt"))
  assert(api.nvim_get_current_buf() == startup)
  check_yank(false)
  fn.win_execute(ordinary_win, "edit another.txt")
  check_yank(false)
  -- A background :normal is not keyboard input in the focused window.
  api.nvim_buf_call(normal, function()
    vim.cmd("normal! gg")
  end)
  check_yank(false, "yank")
  -- A split inside win_execute emits WinEnter but returns without a matching event.
  fn.win_execute(ordinary_win, "split background.md | normal! gg | call wait(20, {-> 0}) | " .. reload)
  assert(api.nvim_get_current_win() == secret_win)
  check_yank(false, "yank")
  check_yank(false)
  api.nvim_set_current_win(ordinary_win)
  check_yank(true)
  api.nvim_set_current_win(secret_win)
  fn.win_execute(secret_win, "split another.txt | call wait(20, {-> 0})")
  check_yank(false, "normal! yy")
  -- Plugins also restore the previous window silently after a temporary visit.
  api.nvim_set_current_win(ordinary_win)
  vim.cmd("noautocmd wincmd p")
  assert(api.nvim_get_current_win() == secret_win)
  check_yank(false)
  api.nvim_set_current_win(ordinary_win)
  check_yank(false, "yank")
  vim.cmd("doautocmd SafeState")
  assert(vim.o.clipboard == "unnamedplus", "Clipboard did not resume in the ordinary window")
  check_yank(true, "yank")
  api.nvim_win_set_buf(secret_win, fn.bufnr(".env"))
  check_yank(true)
  api.nvim_win_set_buf(secret_win, startup)
  api.nvim_set_current_win(secret_win)
  check_yank(false)
  api.nvim_buf_set_lines(0, 0, -1, false, { "replacement" })
  vim.cmd("silent saveas public.txt")
  assert(vim.o.clipboard == "unnamedplus" and require("sensitive").protected(0))
  check_protected()
  check_yank(true)
  vim.cmd.file(".env.renamed")
  vim.cmd(reload)
  check_yank(false)
  vim.cmd.file("public.txt")
  check_yank(true)
  vim.cmd.bunload()
  vim.cmd.edit("public.txt")
  assert(api.nvim_get_current_buf() == startup)
  check_protected()
  check_yank(true)

  check_saveas("source.md", ".env.other")
  check_saveas("argument.md", ".env.argument")
  -- An existing, unloaded target can still have history from a real read.
  fn.writefile({ "ordinary" }, "reuse.txt")
  fn.writefile({ "sample" }, ".env.reused")
  vim.cmd.edit("reuse.txt")
  vim.cmd.edit(".env.reused")
  local reused = api.nvim_get_current_buf()
  vim.cmd.bunload()
  vim.cmd.edit("reuse.txt")
  vim.cmd("silent saveas! .env.reused")
  check_protected()
  vim.cmd.edit("reuse.txt")
  assert(api.nvim_get_current_buf() == reused)
  check_protected()
  check_yank(true)
  vim.cmd.badd("placeholder.md")
  local placeholder = fn.bufnr("placeholder.md")
  vim.bo[placeholder].swapfile = false
  api.nvim_buf_set_name(placeholder, ".env.placeholder")
  assert(not vim.bo[placeholder].undofile and vim.o.clipboard == "unnamedplus")
  api.nvim_buf_set_name(placeholder, "placeholder.md")
  assert(not vim.bo[placeholder].swapfile and vim.bo[placeholder].undofile and should_attach(placeholder))

  fn.writefile({ "example" }, "server.PEM")
  fn.writefile({ "example" }, ".env.local")
  assert(vim.uv.fs_symlink(".env.local", "alias.txt"))
  for _, path in ipairs({ "server.PEM", "alias.txt" }) do
    vim.cmd.edit(path)
    assert(initial_swap[api.nvim_get_current_buf()] == "")
    assert(not vim.bo.swapfile and not vim.bo.undofile and vim.o.clipboard == "")
    api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    vim.cmd("silent write")
    check_protected()
    assert(fn.filereadable(path .. "~") == 0, "Unexpected backup for " .. path)
  end
  vim.cmd.edit("ordinary.txt")
  assert(vim.bo.swapfile and vim.bo.undofile and vim.o.clipboard == "unnamedplus")
  assert(vim.v.errmsg == "", vim.v.errmsg)
end

-- Before startup completes Neovim defers automatic clipboard writes.
vim.schedule(function()
  local ok, err = xpcall(run, debug.traceback)
  if not ok then
    print(err)
    vim.cmd("cquit!")
  end
  print("Neovim privacy tests passed")
  vim.cmd("qa!")
end)

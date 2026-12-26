-- Called by smoke.lua in a trusted temporary project with a PSR12 ruleset.
local api, fn = vim.api, vim.fn
local original = api.nvim_get_current_buf()
local source = { "<main>", "<p>", "<?= 1+2 ?>", "</p>", "</main>" }
local expected = { "<main>", "<p>", "<?= 1 + 2 ?>", "</p>", "</main>" }

local function format()
  api.nvim_feedkeys(vim.keycode("<A-f>"), "xt", false)
end

local function bytes(lines, eol)
  return vim.split(table.concat(lines, eol) .. eol, "\n")
end

local function check_template(name, fileformat, eol)
  local file = "templates/" .. name .. ".php"
  fn.writefile(bytes(source, eol), file, "b")
  vim.cmd.edit(file)
  assert(
    vim.wait(3000, function()
      return #vim.lsp.get_clients({ bufnr = 0, name = "null-ls", method = "textDocument/formatting" }) > 0
    end),
    "Missing formatter for " .. file
  )
  format()
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), expected), "Unexpected formatting for " .. file)
  assert(vim.bo.fileformat == fileformat)
  vim.cmd("silent write")
  assert(vim.deep_equal(fn.readfile(file, "b"), bytes(expected, eol)), "Wrong bytes in " .. file)
end

assert(fn.mkdir("templates") == 1)
check_template("lf", "unix", "\n")
check_template("crlf", "dos", "\r\n")

-- A project standard can require CRLF output even when PHPCBF receives LF.
local bin = "templates/vendor/bin/phpcbf"
fn.mkdir(vim.fs.dirname(bin), "p")
local function stub(command)
  fn.writefile({ "#!/bin/sh", "cat > templates/stdin", command }, bin)
  assert(fn.setfperm(bin, "rwx------") == 1)
end

fn.writefile(bytes(expected, "\r\n"), "templates/stdout", "b")
stub("cat templates/stdout; exit 1")
check_template("crlf-output", "dos", "\r\n")
assert(vim.deep_equal(fn.readfile("templates/stdin", "b"), bytes(source, "\n")), "Expected LF on stdin")

local function check_rejected(command)
  stub(command)
  local before = api.nvim_buf_get_lines(0, 0, -1, false)
  local tick = api.nvim_buf_get_changedtick(0)
  local notify, failed = vim.notify, false
  vim.notify = function(message, ...)
    if type(message) == "string" and vim.startswith(message, "PHPCBF failed") then
      failed = true
    else
      notify(message, ...)
    end
  end
  local ok, err = pcall(format)
  vim.notify = notify
  assert(ok, err)
  assert(failed and api.nvim_buf_get_changedtick(0) == tick, command)
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), before), command)
end
check_rejected("sed 's/main/aside/' templates/stdin")
check_rejected("sed 's/1 + 2/3/' templates/stdin; echo error >&2")
check_rejected("sed 's/1 + 2/3/' templates/stdin; exit 2")
assert(not vim.bo.modified)

-- A processing instruction is still part of the protected HTML. An identifier
-- next to the short echo tag is PHP code and can be spaced by a custom ruleset.
local xml = '<?xml version="1.0"?>'
local compact = { xml, "<main><?=htmlspecialchars($name)?></main>" }
api.nvim_buf_set_lines(0, 0, -1, false, compact)
check_rejected("sed 's/main/aside/' templates/stdin")
stub("sed 's/<?=htmlspecialchars/<?= htmlspecialchars/' templates/stdin")
format()
assert(api.nvim_buf_get_lines(0, 1, 2, false)[1] == "<main><?= htmlspecialchars($name)?></main>")

-- A lookalike processing instruction is not a PHP tag. Protect the text up to
-- the first real tag, even with a different tag later in the same template.
local mixed = { "<?php-stylesheet?>", "<main><?php echo 1+2; ?><?= 3+4 ?></main>" }
api.nvim_buf_set_lines(0, 0, -1, false, mixed)
check_rejected("sed 's/main/aside/' templates/stdin")
check_rejected("sed 's/<?php echo/<?phpBroken echo/' templates/stdin")
check_rejected("sed 's/<?php echo/<?php\fecho/' templates/stdin")
stub("sed 's/1+2/1 + 2/' templates/stdin")
format()
assert(api.nvim_buf_get_lines(0, 1, 2, false)[1] == "<main><?php echo 1 + 2; ?><?= 3+4 ?></main>")

for _, separator in ipairs({ "\f", "\v", "\0" }) do
  local template = "<?php" .. separator .. "foo?> <main><?=1+2?><?php echo 3; ?>"
  api.nvim_buf_set_lines(0, 0, -1, false, { template })
  check_rejected("sed 's/main/aside/' templates/stdin")
end
api.nvim_buf_set_lines(0, 0, -1, false, { "<main><?=1+2?><?php echo 3; ?>" })
stub("sed 's/1+2/1 + 2/' templates/stdin")
format()
assert(api.nvim_get_current_line() == "<main><?=1 + 2?><?php echo 3; ?>")

-- none-ls and Neovim must consume only one final line terminator between them.
table.insert(source, "")
table.insert(expected, "")
for _, eol in ipairs({ "\n", "\r\n" }) do
  local fileformat = eol == "\n" and "unix" or "dos"
  stub("sed 's/1+2/1 + 2/' templates/stdin")
  check_template("blank-" .. fileformat, fileformat, eol)
  stub("cat templates/stdin")
  for _, fix in ipairs({ true, false }) do
    vim.bo.fixendofline = fix
    format()
    assert(not vim.bo.modified and vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), expected))
    assert(vim.deep_equal(fn.readfile("templates/stdin", "b"), bytes(expected, "\n")))
  end
  -- Without a file terminator the last separator belongs to an actual empty line.
  vim.bo.endofline = false
  vim.bo.fixendofline = false
  local tick = api.nvim_buf_get_changedtick(0)
  format()
  assert(tick == api.nvim_buf_get_changedtick(0) and vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), expected))
  assert(vim.deep_equal(fn.readfile("templates/stdin", "b"), expected), "Unexpected terminator on stdin")
  vim.cmd("silent write")
  assert(vim.deep_equal(fn.readfile(fn.bufname(), "b"), vim.split(table.concat(expected, eol), "\n")))
end
api.nvim_set_current_buf(original)

local M = { mason = require("mason.settings").current.install_root_dir }

local trusted_root
local function trust(dir)
  local path = vim.uv.fs_realpath(dir)
  if not path or path == "/" or vim.fn.isdirectory(path) == 0 then
    vim.notify("Choose a valid project directory", vim.log.levels.ERROR)
    return
  end
  trusted_root = path
end

if vim.env.NVIM_TRUSTED_PROJECT and vim.startswith(vim.env.NVIM_TRUSTED_PROJECT, "/") then
  trust(vim.env.NVIM_TRUSTED_PROJECT)
end

vim.api.nvim_create_user_command("TrustProject", function(opts)
  trust(opts.fargs[1])
end, { nargs = 1, complete = "dir", desc = "Allow local tools in one project for this session" })

local function inside(path)
  return path and (path == trusted_root or vim.startswith(path, trusted_root .. "/"))
end

function M.trusted(path)
  if not trusted_root or not path or path == "" then
    return false
  end
  local resolved, _, err = vim.uv.fs_realpath(path)
  if resolved == trusted_root then
    return true
  end
  -- Check both the directory used for discovery and the file, which might be a symlink.
  if not inside(vim.uv.fs_realpath(vim.fs.dirname(path))) then
    return false
  end
  -- Permit a new buffer, but not a dangling link or a resolution error.
  return inside(resolved) or (err == "ENOENT" and not vim.uv.fs_lstat(path))
end

function M.find(start, names, accept)
  if not M.trusted(start) then
    return
  end
  local dir = vim.fn.isdirectory(start) == 1 and start or vim.fs.dirname(start)
  local paths = vim.fs.find(names, {
    path = vim.uv.fs_realpath(dir),
    upward = true,
    stop = vim.fs.dirname(trusted_root),
    type = "file",
    follow = true,
    limit = accept and math.huge or 1,
  })
  for _, path in ipairs(paths) do
    if M.trusted(path) and (not accept or accept(path)) then
      return path
    end
  end
end

function M.package_field(path, field)
  local ok, package = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  if ok and type(package) == "table" then
    return package[field]
  end
end

local prettier_configs = {
  "package.json",
  "package.yaml",
  ".prettierrc",
  ".prettierrc.json",
  ".prettierrc.yml",
  ".prettierrc.yaml",
  ".prettierrc.json5",
}
for _, extension in ipairs({ "js", "ts", "mjs", "mts", "cjs", "cts" }) do
  table.insert(prettier_configs, ".prettierrc." .. extension)
  table.insert(prettier_configs, "prettier.config." .. extension)
end
table.insert(prettier_configs, ".prettierrc.toml")

function M.prettier_config(bufname)
  return M.find(bufname, prettier_configs, function(path)
    return vim.fs.basename(path) ~= "package.json" or M.package_field(path, "prettier")
  end)
end

function M.command(bufname, prefix, name)
  local executable = M.find(bufname, vim.fs.joinpath(prefix, name))
  if executable and vim.fn.executable(executable) == 1 then
    return executable
  end
  return vim.fs.joinpath(M.mason, "bin", name)
end

return M

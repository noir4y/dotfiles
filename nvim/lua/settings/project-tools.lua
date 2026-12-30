local M = { mason = require("mason.settings").current.install_root_dir, trust_version = 0 }

local trusted_root
local function trust(dir)
  local path = vim.uv.fs_realpath(dir)
  if not path or path == "/" or vim.fn.isdirectory(path) == 0 then
    vim.notify("Choose a valid project directory", vim.log.levels.ERROR)
    return
  end
  if path ~= trusted_root then
    trusted_root = path
    M.trust_version = M.trust_version + 1
  end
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

function M.start_formatter(cmd, opts, request, on_exit)
  -- vim.system's timeout only stops the wrapper. Its children can keep the output pipes open.
  local timeout = opts.timeout
  opts.timeout = nil
  opts.detach = vim.fn.has("unix") == 1
  local timer
  local function finish(result)
    if timer then
      timer:close()
      timer = nil
    else
      result.code = 124
    end
    vim.schedule(function()
      on_exit(result)
    end)
  end
  local ok, process = pcall(vim.system, cmd, opts, finish)
  if not ok then
    return false
  end
  local function stop(signal)
    if not timer then
      return
    end
    if opts.detach then
      vim.uv.kill(-process.pid, signal)
    elseif not process:is_closing() then
      process:kill(signal)
    end
  end
  timer = assert(vim.uv.new_timer())
  timer:start(timeout, 0, function()
    stop("sigkill")
    timer:close()
    timer = nil
  end)
  if request.on_spawn then
    request.on_spawn(function()
      stop("sigterm")
    end)
  end
  return true
end

function M.run_formatter(cmd, opts, request)
  -- none-ls runs its generators inside a Plenary coroutine.
  local run = require("plenary.async").wrap(function(resume)
    if not M.start_formatter(cmd, opts, request, resume) then
      resume()
    end
  end, 1)
  local result = run()
  if result and result.code == 0 and result.signal == 0 then
    return result.stdout
  end
end

local function yaml_has_prettier(bufname, path, request)
  assert(vim.fn.filereadable(path) == 1, "Cannot read package.yaml")
  local dir = assert(vim.uv.fs_mkdtemp(vim.fn.tempname() .. "-XXXXXX"))
  local manifest, fallback = dir .. "/package.yaml", dir .. "/.prettierrc"
  local ok, name = pcall(function()
    -- Prettier searches upward. An empty .prettierrc stops discovery after this trusted manifest.
    assert(vim.uv.fs_symlink(path, manifest))
    assert(vim.fn.writefile({}, fallback) == 0)
    local prettier = M.command(bufname, "node_modules/.bin", "prettier")
    local cmd = { prettier, "--find-config-path", dir .. "/input.ts" }
    local root = trusted_root
    local output = M.run_formatter(cmd, { cwd = vim.fs.dirname(bufname), timeout = 1500 }, request)
    assert(not request.is_current or request.is_current())
    assert(output and root == trusted_root and M.trusted(bufname) and M.trusted(path))
    local selected = vim.trim(output)
    assert(vim.fs.basename(vim.fs.dirname(selected)) == vim.fs.basename(dir))
    return vim.fs.basename(selected)
  end)
  vim.uv.fs_unlink(manifest)
  vim.uv.fs_unlink(fallback)
  vim.uv.fs_rmdir(dir)
  assert(ok and (name == "package.yaml" or name == ".prettierrc"), "Prettier configuration lookup failed")
  return name == "package.yaml"
end

function M.prettier_config(bufname, request)
  return M.find(bufname, prettier_configs, function(path)
    local name = vim.fs.basename(path)
    if name == "package.json" then
      local value = M.package_field(path, "prettier")
      return value and value ~= vim.NIL and value ~= 0 and value ~= ""
    end
    return name ~= "package.yaml" or yaml_has_prettier(bufname, path, request)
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

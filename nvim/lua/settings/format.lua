local api = vim.api
local pending = {}

local function trust_version()
  local tools = package.loaded["settings.project-tools"]
  return tools and tools.trust_version or 0
end

local function select_client(buf)
  local fallback
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = "textDocument/formatting" })) do
    if client.name == "null-ls" then
      -- Only consult the plugin once it has attached to this buffer.
      if require("settings.null-ls").available(buf) then
        return client
      end
    elseif not fallback or client.id < fallback.id then
      fallback = client
    end
  end
  return fallback
end

local function cancel(buf)
  local request = pending[buf]
  if not request then
    return
  end
  pending[buf] = nil
  if not request.timer:is_closing() then
    request.timer:close()
  end
  if request.stop then
    request.stop()
  end
  if request.client.requests[request.id] then
    request.client:cancel_request(request.id)
  end
end

api.nvim_create_autocmd({ "BufUnload", "BufFilePost", "FileType" }, {
  callback = function(event)
    cancel(event.buf)
  end,
})

api.nvim_create_autocmd({ "BufWritePre", "BufWritePost" }, {
  callback = function(event)
    local buf = event.buf
    local request = pending[buf]
    if not request then
      return
    end
    if event.event == "BufWritePre" then
      request.saving = vim.bo[buf].modified and request.current(true)
    elseif request.saving and not vim.bo[buf].modified then
      vim.schedule(function()
        local message = "Buffer " .. buf .. " saved. Formatting canceled. Retry with Alt-f."
        if #message > vim.v.echospace then
          message = ("Retry Alt-f [#" .. buf .. "]"):sub(1, vim.v.echospace)
        end
        vim.notify(message, vim.log.levels.WARN)
      end)
    end
  end,
})

local function format()
  local buf = api.nvim_get_current_buf()
  cancel(buf)
  local client = select_client(buf)
  if not client then
    return vim.notify("No formatter available for this buffer", vim.log.levels.WARN)
  end

  local request = { client = client }
  local version, filetype = trust_version(), vim.bo[buf].filetype
  local name, tick = api.nvim_buf_get_name(buf), api.nvim_buf_get_changedtick(buf)
  local function current(before_write)
    return pending[buf] == request
      and trust_version() == version
      and api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].modifiable
      and vim.bo[buf].filetype == filetype
      and (api.nvim_buf_get_name(buf) == name or (before_write and name == ""))
      and api.nvim_buf_get_changedtick(buf) == tick
  end

  local params = vim.lsp.util.make_formatting_params()
  local snapshot
  if client.name == "null-ls" then
    params.is_current = current
    params.on_spawn = function(stop)
      request.stop = stop
    end
    snapshot = require("settings.null-ls").snapshot(buf, params)
  end
  request.current = current
  pending[buf] = request
  request.timer = vim.defer_fn(function()
    if current() then
      vim.notify("Formatting timed out", vim.log.levels.WARN)
    end
    if pending[buf] == request then
      cancel(buf)
    end
  end, 5000)

  local function receive(err, edits)
    if snapshot and api.nvim_buf_is_valid(snapshot) then
      api.nvim_buf_delete(snapshot, { force = true })
    end
    if pending[buf] ~= request then
      return
    end
    local apply = current()
    pending[buf] = nil
    request.timer:close()
    if not apply then
      return
    end
    if err then
      vim.notify("Formatting failed", vim.log.levels.ERROR)
    elseif edits then
      vim.lsp.util.apply_text_edits(edits, buf, client.offset_encoding)
    end
  end
  local sent
  sent, request.id = client:request("textDocument/formatting", params, receive, buf)
  if not sent then
    receive(true)
  end
end

return { format = format }

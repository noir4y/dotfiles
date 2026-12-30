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

local pending = {}

local function format()
  local buf = vim.api.nvim_get_current_buf()
  local client = select_client(buf)
  if not client then
    return vim.notify("No formatter available for this buffer", vim.log.levels.WARN)
  end

  local name = vim.api.nvim_buf_get_name(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local timer, sent, id
  timer = vim.defer_fn(function()
    if pending[buf] == timer then
      pending[buf] = nil
      if client.requests[id] then
        client:cancel_request(id)
      end
      vim.notify("Formatting timed out", vim.log.levels.WARN)
    end
  end, 5000)
  pending[buf] = timer
  local function receive(err, edits)
    if pending[buf] ~= timer then
      return
    end
    pending[buf] = nil
    timer:close()
    if err then
      vim.notify("Formatting failed", vim.log.levels.ERROR)
    elseif
      edits
      and vim.api.nvim_buf_is_loaded(buf)
      and vim.api.nvim_buf_get_name(buf) == name
      and vim.api.nvim_buf_get_changedtick(buf) == tick
    then
      vim.lsp.util.apply_text_edits(edits, buf, client.offset_encoding)
    end
  end
  sent, id = client:request("textDocument/formatting", vim.lsp.util.make_formatting_params(), receive, buf)
  if not sent then
    receive(true)
  end
end

return { format = format }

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

local function format()
  local buf = vim.api.nvim_get_current_buf()
  local client = select_client(buf)
  if client then
    return vim.lsp.buf.format({ bufnr = buf, id = client.id, timeout_ms = 5000 })
  end
  vim.notify("No formatter available for this buffer", vim.log.levels.WARN)
end

return { format = format }

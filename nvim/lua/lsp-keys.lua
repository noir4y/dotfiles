-- Private callbacks let us remove only our own bindings on detach.
local function binding(action, method)
  return {
    method = method and "textDocument/" .. method,
    callback = function()
      action()
    end,
  }
end

return {
  gh = binding(vim.lsp.buf.hover, "hover"),
  ["<C-]>"] = binding(vim.lsp.buf.definition, "definition"),
  gn = binding(vim.lsp.buf.rename, "rename"),
  ga = binding(vim.lsp.buf.code_action, "codeAction"),
  ge = binding(vim.diagnostic.open_float),
}

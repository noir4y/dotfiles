local M = {}

M.patterns = {
  ".env",
  ".env.*",
  "*.pem",
  "*.key",
  "*.p12",
  "*.pfx",
  "id_rsa",
  "id_dsa",
  "id_ecdsa",
  "id_ecdsa_sk",
  "id_ed25519",
  "id_ed25519_sk",
}

-- 'backupskip' also uses these globs and obeys 'fileignorecase'.
for i, glob in ipairs(M.patterns) do
  M.patterns[i] = glob:gsub("%l", function(letter)
    return "[" .. letter .. letter:upper() .. "]"
  end)
end

local pattern = vim.regex(vim.fn.glob2regpat("{" .. table.concat(M.patterns, ",") .. "}"))

local function matches_name(path)
  return pattern:match_str(vim.fs.basename(path)) ~= nil
end

function M.is_alias(path)
  local link = path ~= "" and vim.uv.fs_readlink(path)
  if not link then
    return false
  end
  -- Also cover a new file behind a dangling link.
  return matches_name(link) or matches_name(vim.uv.fs_realpath(path) or "")
end

function M.matches(path)
  return matches_name(path) or M.is_alias(path)
end

function M.protected(buf)
  return vim.b[buf].sensitive_history or M.matches(vim.api.nvim_buf_get_name(buf))
end

-- Apply buffer-lifetime protections and return whether the current name is sensitive.
function M.refresh(buf)
  local private = M.matches(vim.api.nvim_buf_get_name(buf))
  local b, bo = vim.b[buf], vim.bo[buf]
  if private or b.sensitive_history then
    if vim.api.nvim_buf_is_loaded(buf) then
      -- :file and :saveas retain undo history, including deleted lines.
      b.sensitive_history = true
      b.sensitive_options = nil
    elseif not b.sensitive_history and not b.sensitive_options then
      -- Guard before swap opens. :saveas may give this unloaded buffer the old, ordinary name.
      -- Enter its context to initialize local options for secondary command-line files.
      b.sensitive_options = vim.api.nvim_buf_call(buf, function()
        return { swapfile = bo.swapfile, undofile = bo.undofile }
      end)
    end
    bo.swapfile, bo.undofile = false, false
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, name = "copilot" })) do
      vim.lsp.buf_detach_client(buf, client.id)
    end
  elseif b.sensitive_options then
    local saved = b.sensitive_options
    bo.swapfile, bo.undofile = saved.swapfile, saved.undofile
    b.sensitive_options = nil
  end
  return private
end

return M
